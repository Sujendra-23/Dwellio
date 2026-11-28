import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from fastapi import HTTPException
from fastapi.testclient import TestClient
from server.main import create_app, Settings
from server.recommendations import recommend
from server.offers import product_key, ROOT

class RecommendationTests(unittest.TestCase):
    def setUp(self):
        self.catalog=json.loads((ROOT/'assets/catalog.json').read_text())
    def test_country_filters_and_unsupported_country_is_empty(self):
        for country in ['IN','US']:
            result=recommend(country)
            self.assertTrue(result['items']);ids={p['id'] for p in self.catalog if p['country']==country}
            self.assertTrue(all(row['productId'] in ids and row['deliveryStatus']=='unconfirmed' for row in result['items']))
            self.assertFalse(result['checkoutAvailabilityVerified'])
        self.assertEqual(recommend('CA')['items'],[])
    def test_exact_postcode_feed_changes_ranking_without_street_address(self):
        products=[p for p in self.catalog if p['country']=='IN'];selected=products[-1]
        row={**selected,'productKey':product_key(selected),'postalCodes':['560001'],'stock':'available','delivery':'unknown'}
        with tempfile.TemporaryDirectory() as folder:
            path=Path(folder)/'feed.json';path.write_text(json.dumps([row]))
            with patch.dict('os.environ',{'DWELLIO_OFFER_FEED_FILE':str(path)}):
                matching=recommend('IN','560001');other=recommend('IN','110001')
        self.assertEqual(matching['items'][0]['productId'],selected['id']);self.assertEqual(matching['items'][0]['deliveryStatus'],'postcode_match')
        self.assertTrue(all(i['deliveryStatus']=='unconfirmed' for i in other['items']))
        self.assertNotIn('address',json.dumps(matching).lower())
    def test_invalid_or_wrong_sku_unavailable_feed_never_promoted(self):
        selected=next(p for p in self.catalog if p['country']=='IN');row={**selected,'productKey':product_key(selected),'postalCodes':['560001'],'stock':'available'}
        variants=[{**row,'productKey':'IKEA:wrong'},{**row,'stock':'unavailable'},{**row,'url':'https://untrusted.example/product'},{**row,'country':'US'}]
        with tempfile.TemporaryDirectory() as folder:
            path=Path(folder)/'feed.json';path.write_text(json.dumps(variants))
            with patch.dict('os.environ',{'DWELLIO_OFFER_FEED_FILE':str(path)}):result=recommend('IN','560001')
        self.assertTrue(all(i['deliveryStatus']=='unconfirmed' for i in result['items']))
    def test_validation_and_missing_feed_fallback(self):
        for country,postal in [('INVALID','123'),('US','<script>'),('IN','1'*21)]:
            with self.assertRaises(HTTPException):recommend(country,postal)
        with patch.dict('os.environ',{'DWELLIO_OFFER_FEED_FILE':'/missing-feed'}):self.assertTrue(recommend('IN')['items'])
    def test_public_endpoint_works_without_ai_or_service_code(self):
        with tempfile.TemporaryDirectory() as folder:
            with TestClient(create_app(Settings(directory=Path(folder),openai_key='',access_code=''))) as client:
                response=client.get('/api/recommendations',params={'country':'US','postal':'90210'})
                self.assertEqual(response.status_code,200);self.assertEqual(response.json()['postalCode'],'90210');self.assertEqual(response.headers['Cache-Control'],'no-store')
if __name__=='__main__':unittest.main()
