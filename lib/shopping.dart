import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'design_service.dart';
import 'domain.dart';
import 'ui_common.dart';
import 'design.dart';

class ShoppingOffer {
  final String productKey,
      country,
      currency,
      retailer,
      url,
      checkedAt,
      source,
      stock,
      delivery;
  final double price;
  const ShoppingOffer({
    required this.productKey,
    required this.country,
    required this.currency,
    required this.retailer,
    required this.url,
    required this.checkedAt,
    required this.price,
    this.source = 'catalog_snapshot',
    this.stock = 'unknown',
    this.delivery = 'unknown',
  });
  factory ShoppingOffer.product(Product p) => ShoppingOffer(
    productKey: p.productKey,
    country: p.country,
    currency: p.currency,
    retailer: p.retailer,
    url: p.url,
    checkedAt: p.checkedAt,
    price: p.price ?? double.nan,
  );
  factory ShoppingOffer.fromJson(Map<String, dynamic> j) => ShoppingOffer(
    productKey: j['productKey'],
    country: j['country'],
    currency: j['currency'],
    retailer: j['retailer'],
    url: j['url'],
    checkedAt: j['checkedAt'],
    price: (j['price'] as num).toDouble(),
    source: j['source'] ?? 'catalog_snapshot',
    stock: j['stock'] ?? 'unknown',
    delivery: j['delivery'] ?? 'unknown',
  );
  bool get fresh {
    final date = DateTime.tryParse(checkedAt);
    if (date == null || source == 'catalog_snapshot') return false;
    final age = DateTime.now().toUtc().difference(date.toUtc());
    return !age.isNegative && age < const Duration(hours: 24);
  }
}

bool safeShopUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.contains('.') &&
      uri.userInfo.isEmpty &&
      (!uri.hasPort || uri.port == 443) &&
      !RegExp(r'^[\d.]+$').hasMatch(uri.host) &&
      !uri.host.endsWith('.local') &&
      uri.host != 'localhost';
}

List<ShoppingOffer> eligibleOffers(
  Product product,
  String market,
  List<ShoppingOffer> offers,
) {
  final currency = market == 'IN' ? 'INR' : 'USD';
  final valid = offers
      .where(
        (o) =>
            o.productKey == product.productKey &&
            o.country == market &&
            o.currency == currency &&
            o.price.isFinite &&
            o.price > 0 &&
            o.stock != 'unavailable' &&
            o.delivery != 'unavailable' &&
            safeShopUrl(o.url),
      )
      .toList();
  // Live/authorized recent checks take priority over historical snapshots.
  valid.sort((a, b) {
    final recent = (b.fresh ? 1 : 0).compareTo(a.fresh ? 1 : 0);
    return recent != 0 ? recent : a.price.compareTo(b.price);
  });
  final seen = <String>{};
  return valid.where((o) => seen.add(o.url)).toList();
}

Future<void> openLowestPrice(
  BuildContext context,
  Product product,
  List<Product> catalog, {
  String? market,
  String postal = '',
}) => openPage(
  context,
  ShoppingPage(
    product: product,
    catalog: catalog,
    market: market ?? product.country,
    postal: postal,
  ),
);

class ShoppingPage extends StatefulWidget {
  final Product product;
  final List<Product> catalog;
  final String market, postal;
  const ShoppingPage({
    super.key,
    required this.product,
    required this.catalog,
    required this.market,
    this.postal = '',
  });
  @override
  State<ShoppingPage> createState() => _ShoppingPageState();
}

class _ShoppingPageState extends State<ShoppingPage> {
  List<ShoppingOffer> offers = [];
  bool loading = true;
  String? message;
  final client = http.Client();
  @override
  void initState() {
    super.initState();
    resolve();
  }

  @override
  void dispose() {
    client.close();
    super.dispose();
  }

  Future<void> resolve({bool automatic = true}) async {
    if (mounted) setState(() => loading = true);
    var candidates = widget.catalog.map(ShoppingOffer.product).toList();
    String? problem;
    if (DesignService.apiUrl.isNotEmpty) {
      try {
        final uri =
            Uri.parse(
              '${DesignService.apiUrl}/api/offers/${Uri.encodeComponent(widget.product.id)}',
            ).replace(
              queryParameters: {
                'country': widget.market,
                'postal': widget.postal,
              },
            );
        final response = await client
            .get(uri)
            .timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) throw const FormatException();
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        candidates = (data['offers'] as List)
            .map((j) => ShoppingOffer.fromJson(Map<String, dynamic>.from(j)))
            .toList();
      } catch (_) {
        problem =
            'Live prices could not be refreshed. Historical listings are shown where available.';
      }
    } else {
      problem =
          'Live price comparison is not connected in this build. Listings below use recorded catalog prices.';
    }
    final sorted = eligibleOffers(widget.product, widget.market, candidates);
    if (!mounted) return;
    setState(() {
      offers = sorted;
      message = problem;
      loading = false;
    });
    if (automatic && offers.isNotEmpty) await visit(offers.first);
  }

  Future<void> visit(ShoppingOffer offer) async {
    if (!safeShopUrl(offer.url)) return;
    try {
      final opened = await launchUrl(
        Uri.parse(offer.url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) {
        setState(
          () => message =
              'A browser could not be opened. Retry the seller link below.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'The seller page could not be opened. Retry when a browser is available.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return AppPage(
      title: 'Lowest listed price',
      child: loading
          ? const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Checking exact-product prices',
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  height: 190,
                  decoration: BoxDecoration(
                    color: c.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: ProductShape(product: widget.product),
                ),
                const SizedBox(height: 20),
                Text(
                  widget.product.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 14),
                if (offers.isNotEmpty) ...[
                  Text(
                    money(offers.first.price, widget.market),
                    style: Theme.of(
                      context,
                    ).textTheme.headlineLarge?.copyWith(color: c.primary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${offers.first.retailer} · ${offers.first.fresh ? 'Lowest recently checked listing' : 'Lowest recorded listing'}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 18),
                  ActionButton(
                    'Open lowest listing',
                    onPressed: () => visit(offers.first),
                  ),
                  const SizedBox(height: 18),
                ] else
                  const Text(
                    'No priced listing for this exact product is available in this market.',
                  ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      message!,
                      style: TextStyle(color: c.onSurfaceVariant),
                    ),
                  ),
                Text(
                  'Compares the exact product and variant in ${widget.market == 'IN' ? 'India' : 'the United States'}. Shipping, taxes and discounts may change the checkout total.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant),
                ),
                const SectionTitle('Connected listings'),
                Text(
                  '${offers.where((o) => o.fresh).length} recent checks · ${offers.length} known listing${offers.length == 1 ? '' : 's'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (offers.length == 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Only one seller is connected for this item. A cheaper price elsewhere has not been ruled out.',
                    ),
                  ),
                for (final offer in offers)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${offer.retailer} · ${money(offer.price, widget.market)}',
                    ),
                    subtitle: Text(
                      '${offer.fresh ? 'Recently checked' : 'Recorded price'} · Stock: ${offer.stock}\nPostal delivery: ${offer.delivery}',
                    ),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () => visit(offer),
                  ),
                ActionButton(
                  'Refresh prices',
                  secondary: true,
                  onPressed: () => resolve(automatic: false),
                ),
              ],
            ),
    );
  }
}
