import 'package:dwellio/domain.dart';
import 'package:dwellio/shopping.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final product = Product.fromJson({
    'id': 'IN-10489009',
    'productKey': 'IKEA:10489009',
    'name': 'Sofa',
    'category': 'sofa',
    'country': 'IN',
    'currency': 'INR',
    'retailer': 'IKEA',
    'url': 'https://www.ikea.com/in/en/p/sofa/',
    'checkedAt': '2026-11-21',
    'price': 10000,
  });
  ShoppingOffer offer(
    String url,
    double price, {
    String key = 'IKEA:10489009',
    String country = 'IN',
    String currency = 'INR',
    String stock = 'available',
    String delivery = 'unknown',
    bool fresh = true,
  }) => ShoppingOffer(
    productKey: key,
    country: country,
    currency: currency,
    retailer: 'Retailer',
    url: url,
    checkedAt: fresh
        ? DateTime.now()
              .toUtc()
              .subtract(const Duration(minutes: 1))
              .toIso8601String()
        : '2020-01-01',
    price: price,
    stock: stock,
    delivery: delivery,
    source: fresh ? 'authorized_feed' : 'catalog_snapshot',
  );
  test('lowest price is for the exact variant, country and currency only', () {
    final result = eligibleOffers(product, 'IN', [
      offer('https://seller.example/a', 9000),
      offer('https://seller.example/b', 8000),
      offer('https://seller.example/wrong-variant', 100, key: 'IKEA:10489010'),
      offer(
        'https://seller.example/wrong-country',
        50,
        country: 'US',
        currency: 'USD',
      ),
      offer('https://seller.example/wrong-currency', 20, currency: 'USD'),
    ]);
    expect(result.map((o) => o.price), [8000, 9000]);
    expect(result.first.url, 'https://seller.example/b');
  });
  test('unavailable, unsafe and malformed offers cannot win', () {
    final result = eligibleOffers(product, 'IN', [
      offer('https://seller.example/unavailable', 1, stock: 'unavailable'),
      offer('https://seller.example/no-delivery', 1, delivery: 'unavailable'),
      offer('http://seller.example/insecure', 1),
      offer('https://user:secret@seller.example/', 1),
      offer('https://seller.example/nan', double.nan),
      offer('https://seller.example/negative', -1),
      offer('https://seller.example/valid', 100),
    ]);
    expect(result.single.price, 100);
  });
  test(
    'a refreshed listing replaces the same URL snapshot and stale prices are labeled',
    () {
      final result = eligibleOffers(product, 'IN', [
        offer('https://seller.example/same', 50, fresh: false),
        offer('https://seller.example/same', 150),
        offer('https://seller.example/old', 10, fresh: false),
      ]);
      expect(result.first.price, 150);
      expect(result.length, 2);
      expect(result.last.fresh, false);
    },
  );
}
