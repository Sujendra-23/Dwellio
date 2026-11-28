"""Country catalog and exact-postcode feed recommendations. Never needs a street address."""
import json
import os
from pathlib import Path
import re
from fastapi import HTTPException
from server.offers import ROOT, product_key, valid_offer

def recommend(country, postal=''):
    country=country.strip().upper();postal=postal.strip().upper()
    if not re.fullmatch('[A-Z]{2}',country) or len(postal)>20 or not re.fullmatch(r'[A-Z0-9 -]*',postal):
        raise HTTPException(422,'Choose a country and valid postal code.')
    catalog=json.loads((ROOT/'assets/catalog.json').read_text())
    feed=[];name=os.getenv('DWELLIO_OFFER_FEED_FILE','')
    if name:
        path=Path(name);path=path if path.is_absolute() else ROOT/path
        if path.is_file() and path.stat().st_size<=5*1024*1024:
            try:
                value=json.loads(path.read_text());feed=value if isinstance(value,list) else []
            except (OSError,ValueError):pass
    items=[]
    for p in catalog:
        if p['country']!=country:continue
        matches=[]
        for row in feed:
            if not isinstance(row,dict):continue
            codes=row.get('postalCodes',[])
            if not isinstance(codes,list) or not postal or postal not in codes:continue
            offer=valid_offer({**row,'source':'authorized_feed'},product_key(p),country,postal)
            if offer and offer['delivery']=='available':matches.append(offer)
        confirmed=bool(matches)
        items.append({'productId':p['id'],'deliveryStatus':'postcode_match' if confirmed else 'unconfirmed','reason':f'Seller feed lists delivery to {postal}' if confirmed else 'Country catalog · delivery unconfirmed'})
    # Known postcode coverage leads, while the original catalog order stays stable.
    items.sort(key=lambda row:0 if row['deliveryStatus']=='postcode_match' else 1)
    return {'country':country,'postalCode':postal,'items':items,'checkoutAvailabilityVerified':False}

def register_recommendations(app):
    @app.get('/api/recommendations')
    def recommendations(country:str='IN',postal:str=''):
        return recommend(country,postal)
