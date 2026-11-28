import json
import os
import tempfile
import unittest
from unittest.mock import patch
import httpx
from server import offers


class OfferTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        offers._cache.clear()
        self.row=next(p for p in json.loads((offers.ROOT/'assets/catalog.json').read_text()) if p['country']=='IN')
        self.key=offers.product_key(self.row)

    async def test_live_product_price_requires_same_sku_currency_and_market(self):
        sku=self.row['id'].split('-',1)[1]
        product={'@type':'Product','sku':sku,'offers':{'price':'1234','priceCurrency':'INR','availability':'https://schema.org/InStock'}}
        def handler(request):
            self.assertEqual(request.url.host,'www.ikea.com')
            return httpx.Response(200,text='<script type="application/ld+json">'+json.dumps(product)+'</script>')
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            result=await offers.lookup(self.row['id'],'IN','',client)
        live=next(o for o in result['offers'] if o['url']==self.row['url'])
        self.assertEqual(live['price'],1234)
        self.assertEqual(live['source'],'retailer_live')
        self.assertFalse(result['checkoutTotalVerified'])

    async def test_other_variant_cannot_supply_a_cheaper_price(self):
        product={'@type':'Product','sku':'different','offers':{'price':1,'priceCurrency':'INR'}}
        async with httpx.AsyncClient(transport=httpx.MockTransport(lambda r:httpx.Response(200,text='<script type="application/ld+json">'+json.dumps(product)+'</script>'))) as client:
            result=await offers.lookup(self.row['id'],'IN','',client)
        self.assertTrue(all(o['source']=='catalog_snapshot' for o in result['offers']))

    async def test_authorized_feed_matches_postcode_and_exact_identity(self):
        row={**self.row,'productKey':self.key,'price':500,'url':'https://seller.example/sku','stock':'available','delivery':'unknown','checkedAt':'2026-11-23T00:00:00Z','postalCodes':['560001']}
        with tempfile.NamedTemporaryFile(mode='w',suffix='.json') as file:
            json.dump([row],file);file.flush()
            with patch.dict(os.environ,{'DWELLIO_OFFER_FEED_FILE':file.name,'DWELLIO_RETAILER_HOSTS':'www.ikea.com,seller.example'}):
                async with httpx.AsyncClient(transport=httpx.MockTransport(lambda r:httpx.Response(503))) as client:
                    accepted=await offers.lookup(self.row['id'],'IN','560001',client)
                    refused=await offers.lookup(self.row['id'],'IN','999999',client)
        self.assertTrue(any(o['retailer']==row['retailer'] and o['url']==row['url'] for o in accepted['offers']))
        self.assertFalse(any(o['url']==row['url'] for o in refused['offers']))

    async def test_live_out_of_stock_listing_is_excluded(self):
        sku=self.row['id'].split('-',1)[1]
        product={'@type':'Product','sku':sku,'offers':{'price':1,'priceCurrency':'INR','availability':'https://schema.org/OutOfStock'}}
        async with httpx.AsyncClient(transport=httpx.MockTransport(lambda r:httpx.Response(200,text='<script type="application/ld+json">'+json.dumps(product)+'</script>'))) as client:
            result=await offers.lookup(self.row['id'],'IN','',client)
        self.assertFalse(any(o['url']==self.row['url'] for o in result['offers']))


if __name__=='__main__':unittest.main()
