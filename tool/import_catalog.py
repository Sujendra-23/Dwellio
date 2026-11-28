"""Import a small factual, source-linked catalog from public IKEA product pages.

No retailer images, reviews or product descriptions are copied into the app.
Retailer stock and postcode delivery always remain unverified.
"""
import asyncio
from datetime import datetime, timezone
from fractions import Fraction
import json
import html
from pathlib import Path
import re
import httpx

ROOT = Path(__file__).resolve().parents[1]
CATEGORIES = {
    'sofa': ('two-seat-sofas-10668', 'loveseats-10668'),
    'chair': ('armchairs-chaises-fu006', 'armchairs-chaises-fu006'),
    'table': ('coffee-tables-10716', 'coffee-tables-10716'),
    'lamp': ('floor-lamps-10731', 'floor-lamps-10731'),
    'shelf': ('bookcases-shelving-units-st002', 'bookcases-shelving-units-st002'),
    'desk': ('desks-computer-desks-20649', 'desks-computer-desks-20649'),
    'rug': ('rugs-10653', 'rugs-10653'),
    'bed': ('beds-bm003', 'beds-bm003'),
    'dining_table': ('dining-tables-21825', 'dining-tables-21825'),
}


def mm(value):
    if not value:
        return None
    text = str(value)
    metric = re.search(r'(\d+(?:\.\d+)?)\s*cm', text)
    if metric:
        return round(float(metric.group(1)) * 10)
    millimetres = re.search(r'(\d+(?:\.\d+)?)\s*mm\b', text)
    if millimetres:
        return round(float(millimetres.group(1)))
    feet = re.match(r"\s*(\d+)\s*['′]\s*([\d\s./]*)", text)
    if feet:
        try:
            inches = sum(float(Fraction(x)) for x in feet.group(2).split())
            return round((float(feet.group(1)) * 12 + inches) * 25.4)
        except ValueError:
            return None
    inches = re.match(r'([\d\s./]+)', text)
    if inches and ('"' in text or '″' in text or 'inch' in text):
        try:
            return round(sum(float(Fraction(x)) for x in inches.group(1).split()) * 25.4)
        except ValueError:
            return None
    return None


async def main():
    semaphore = asyncio.Semaphore(5)
    rows = []
    async with httpx.AsyncClient(follow_redirects=True, timeout=30) as client:
        async def fetch(url):
            async with semaphore:
                response = await client.get(url)
                response.raise_for_status()
                return response.text

        async def category(market, category, slug):
            base = f'https://www.ikea.com/{market.lower()}/en/'
            try:
                page = await fetch(base + f'cat/{slug}/')
                urls = list(dict.fromkeys(u.split('#')[0] for u in re.findall(
                    re.escape(base) + r'p/[^"<>? ]+', page)))
                count = 0
                for url in urls[:7]:
                    try:
                        content = await fetch(url)
                        products = []
                        for block in re.findall(r'<script[^>]+type=["\']application/ld\+json["\'][^>]*>(.*?)</script>', content, re.S):
                            obj = json.loads(block)
                            if isinstance(obj, dict) and obj.get('@type') == 'Product':
                                products.append(obj)
                        if not products:
                            continue
                        p = products[0]
                        offer = p.get('offers', {})
                        if isinstance(offer, list):
                            offer = offer[0]
                        width = mm(p.get('width'))
                        depth = mm(p.get('depth') or p.get('length'))
                        height = mm(p.get('height'))
                        # IKEA omits sofa/bed height from some Product JSON-LD.
                        # Read labeled product measurements (never package sizes).
                        measurements = {}
                        for row in re.findall(r'<li class="pipf-measurements-tab__measurement-row"[^>]*>(.*?)</li>', content, re.S):
                            label = re.search(r'class="pipf-measurements-tab__measurement-(?:name|label)"[^>]*>(.*?)</span>', row, re.S)
                            value = re.search(r'class="pipf-measurements-tab__measurement-value"[^>]*>(.*?)</span>', row, re.S)
                            if label and value:
                                measurements[html.unescape(re.sub('<[^>]+>', '', label.group(1))).strip().lower().rstrip(':')] = mm(html.unescape(re.sub('<[^>]+>', '', value.group(1))))
                        height = height or measurements.get('height including back cushions') or measurements.get('height backrest') or measurements.get('height') or measurements.get('headboard height')
                        if category == 'rug':
                            height = height or measurements.get('thickness')
                        diameters = [v for k,v in measurements.items() if 'diameter' in k and v]
                        if category == 'lamp' and diameters:
                            width = width or max(diameters)
                            depth = depth or max(diameters)
                        # Unknown geometry is never guessed.
                        name = p.get('name', '').split(' - ')[0]
                        rows.append(dict(id=market+'-'+p.get('sku', p.get('mpn',url.split('-')[-1].strip('/'))).replace('.',''),
                            name=name, category=category, country=market,
                            color=p.get('color',''), width=width, depth=depth, height=height,
                            price=float(offer['price']) if offer.get('price') else None,
                            currency=offer.get('priceCurrency', 'INR' if market=='IN' else 'USD'),
                            url=url, retailer='IKEA', stock='unknown', delivery='unknown',
                            checkedAt=datetime.now(timezone.utc).isoformat(),
                            dimensionSource=url))
                        count += 1
                        if count == (2 if category in ['sofa','chair','table'] else 1):
                            break
                    except (httpx.HTTPError, ValueError, KeyError):
                        continue
                print(market, category, count, flush=True)
            except httpx.HTTPError as error:
                print(market,category,type(error).__name__,flush=True)

        await asyncio.gather(*(category(market, cat, slugs[i])
            for i,market in enumerate(['IN','US']) for cat,slugs in CATEGORIES.items()))
    unique = {p['id']:p for p in rows}
    target = ROOT/'assets/catalog.json'
    target.parent.mkdir(exist_ok=True)
    target.write_text(json.dumps(list(unique.values()), indent=2, ensure_ascii=False))
    print('Saved',len(unique),'source-linked offers; known footprints:',sum(bool(p['width'] and p['depth']) for p in unique.values()))


if __name__ == '__main__':
    asyncio.run(main())
