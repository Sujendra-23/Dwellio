"""Exact-product offer lookup. No model-generated identities or seller URLs.

IKEA is refreshed from its public Product JSON-LD. Additional offers may be
supplied through the operator's authorized feed file, matched by explicit SKU
productKey, country and currency. No room/user data is sent to retailers.
"""
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import time
from urllib.parse import urlparse
import httpx

ROOT=Path(__file__).resolve().parents[1]
_cache={}


def product_key(row):
    return row.get('productKey') or row['retailer']+':'+re.sub(r'^(IN|US)-','',row['id'])


def valid_offer(row,key,country,postal=''):
    try:
        uri=urlparse(row['url']); price=float(row['price'])
        if row.get('productKey')!=key or row['country']!=country or row['currency']!=('INR' if country=='IN' else 'USD'):
            return None
        if not 0<price<1_000_000_000 or uri.scheme!='https' or uri.username or uri.password or uri.port not in (None,443):
            return None
        hosts=set(os.getenv('DWELLIO_RETAILER_HOSTS','www.ikea.com').split(','))
        if uri.hostname not in hosts:
            return None
        offer={k:row.get(k,'unknown') for k in ('productKey','country','currency','retailer','url','checkedAt','source','stock','delivery')}
        offer['price']=price
        codes=row.get('postalCodes',[])
        if codes:
            offer['delivery']='unknown' if not postal else 'available' if postal in codes else 'unavailable'
        if offer['stock']=='unavailable' or offer['delivery']=='unavailable':
            return None
        return offer
    except (KeyError,TypeError,ValueError):
        return None


async def lookup(product_id,country,postal,client=None):
    cache_key=(product_id,country,postal)
    if cache_key in _cache and time.monotonic()-_cache[cache_key][0]<900:
        return _cache[cache_key][1]
    catalog=json.loads((ROOT/'assets/catalog.json').read_text())
    product=next((p for p in catalog if p['id']==product_id),None)
    if product is None:
        return None
    key=product_key(product)
    rows=[{**p,'productKey':product_key(p),'source':'catalog_snapshot','stock':'unknown','delivery':'unknown'} for p in catalog if product_key(p)==key and p['country']==country]
    feed=os.getenv('DWELLIO_OFFER_FEED_FILE','')
    if feed:
        path=Path(feed)
        if not path.is_absolute():path=ROOT/path
        # The feed is server-operator configuration, never a client upload.
        if path.is_file() and path.stat().st_size<=5*1024*1024:
            try:
                items=json.loads(path.read_text())
                if isinstance(items,list): rows.extend({**p,'source':'authorized_feed'} for p in items if isinstance(p,dict))
            except (OSError,ValueError):pass
    if client is None:
        async with httpx.AsyncClient(follow_redirects=False,timeout=8) as connection:
            await refresh_ikea(rows,connection)
    else:
        await refresh_ikea(rows,client)
    offers=[o for row in rows if (o:=valid_offer(row,key,country,postal))]
    # Snapshots remain available for transparent fallback; recently checked
    # prices override the same URL in the phone's ranking logic.
    result={'productKey':key,'country':country,'offers':offers,'basis':'item_price','checkoutTotalVerified':False}
    if len(_cache)>=128:_cache.pop(next(iter(_cache)))
    _cache[cache_key]=(time.monotonic(),result)
    return result


async def refresh_ikea(rows,client):
    for row in rows:
        uri=urlparse(row.get('url',''))
        if row.get('source')!='catalog_snapshot' or uri.scheme!='https' or uri.hostname!='www.ikea.com':continue
        try:
            response=await client.get(row['url'],timeout=8,follow_redirects=False)
            if response.status_code!=200 or len(response.content)>5*1024*1024:continue
            blocks=re.findall(r'<script[^>]+type=["\']application/ld\+json["\'][^>]*>(.*?)</script>',response.text,re.S)
            for block in blocks:
                data=json.loads(block)
                if not isinstance(data,dict) or data.get('@type')!='Product':continue
                sku=str(data.get('sku') or data.get('mpn') or '').replace('.','')
                expected=re.sub(r'^(IN|US)-','',row['id'])
                if not sku or sku!=expected:continue
                offer=data.get('offers',{})
                if isinstance(offer,list):offer=offer[0] if offer else {}
                if offer.get('priceCurrency')!=row['currency']:continue
                price=float(offer['price'])
                if not 0<price<1_000_000_000:continue
                row.update(price=price,source='retailer_live',checkedAt=datetime.now(timezone.utc).isoformat())
                availability=offer.get('availability','')
                row['stock']='unavailable' if availability.endswith(('OutOfStock','Discontinued','SoldOut')) else 'available' if availability.endswith('InStock') else 'unknown'
                break
        except (httpx.HTTPError,ValueError,KeyError,TypeError):continue
