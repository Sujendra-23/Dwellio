import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_store.dart';
import 'domain.dart';
import 'ui_common.dart';
import 'shopping.dart';
import 'design.dart';

IconData categoryIcon(String category) => switch (category) {
  'sofa' => Icons.weekend_outlined,
  'chair' => Icons.chair_alt_outlined,
  'table' || 'dining_table' => Icons.table_restaurant_outlined,
  'lamp' => Icons.light_outlined,
  'bed' => Icons.bed_outlined,
  'desk' => Icons.desk_outlined,
  'rug' => Icons.crop_landscape,
  _ => Icons.inventory_2_outlined,
};

class CatalogPage extends StatefulWidget {
  final AppStore store;
  final String? market, category;
  final String initialQuery;
  final bool selecting;
  const CatalogPage({
    super.key,
    required this.store,
    this.market,
    this.category,
    this.selecting = false,
    this.initialQuery = '',
  });
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final query = TextEditingController();
  late String market, category;
  bool global = false;
  @override
  void initState() {
    super.initState();
    market = widget.market ?? widget.store.country;
    category = widget.category ?? 'All';
    query.text = widget.initialQuery;
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final products = widget.store.catalog
        .where(
          (p) =>
              (global || p.country == market) &&
              (category == 'All' || p.category == category) &&
              query.text
                  .toLowerCase()
                  .replaceAll(RegExp(r'\bsofas\b'), 'sofa')
                  .replaceAll(RegExp(r'\bchairs\b'), 'chair')
                  .split(RegExp(r'\s+'))
                  .every(
                    (word) => '${p.name} ${p.category} ${p.color}'
                        .toLowerCase()
                        .contains(word),
                  ),
        )
        .toList();
    final colors = Theme.of(context).colorScheme;
    return AppPage(
      title: widget.selecting ? 'Choose furniture' : 'Discover',
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!widget.selecting) ...[
                    Text(
                      'Find your next favourite',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Furniture for the way you live.',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 20),
                  ],
                  isIOS
                      ? CupertinoSearchTextField(
                          controller: query,
                          placeholder: 'Search furniture or a color',
                          onChanged: (_) => setState(() {}),
                        )
                      : TextField(
                          controller: query,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Search furniture or a color',
                          ),
                        ),
                  const SizedBox(height: 12),
                  if (!widget.selecting)
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceField(
                            'Shopping country',
                            value: market == 'IN' ? 'India' : 'United States',
                            choices: const ['India', 'United States'],
                            onChanged: (v) => setState(
                              () => market = v == 'India' ? 'IN' : 'US',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        IconButton(
                          tooltip: global
                              ? 'Show local market'
                              : 'Explore other markets',
                          isSelected: global,
                          icon: const Icon(Icons.public_outlined),
                          selectedIcon: Icon(
                            Icons.public,
                            color: colors.primary,
                          ),
                          onPressed: () => setState(() => global = !global),
                        ),
                      ],
                    ),
                  if (widget.category == null)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final cat in [
                            'All',
                            ...widget.store.catalog
                                .map((p) => p.category)
                                .toSet(),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(cat.replaceAll('_', ' ')),
                                selected: category == cat,
                                onSelected: (_) =>
                                    setState(() => category = cat),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      '${products.length} items · ${global
                          ? 'All markets'
                          : market == 'IN'
                          ? 'India'
                          : 'United States'}\nRecorded prices. Shape previews are illustrative; verify stock and delivery at the seller.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (products.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No matching items. Try a different search.'),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  return SliverGrid(
                    delegate: SliverChildBuilderDelegate(
                      (context, n) => productCard(products[n]),
                      childCount: products.length,
                    ),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 280,
                      mainAxisExtent: 310 + 110 * (scale - 1),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 16,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget productCard(Product p) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          if (!widget.selecting) {
            await openLowestPrice(
              context,
              p,
              widget.store.catalog,
              market: global ? p.country : market,
            );
            return;
          }
          final chosen = await openPage<Product>(
            context,
            ProductPage(
              product: p,
              selecting: true,
              catalog: widget.store.catalog,
            ),
          );
          if (chosen != null && mounted) Navigator.pop(context, chosen);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 138,
              width: double.infinity,
              child: ColoredBox(
                color: c.surfaceContainerLow,
                child: ProductShape(product: p),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      money(p.price, p.country),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    Text(
                      p.sizeLabel,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${p.retailer} · ${p.country}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: c.onSurfaceVariant),
                          ),
                        ),
                        Icon(
                          widget.selecting
                              ? Icons.add_circle_outline
                              : Icons.open_in_new,
                          size: 18,
                          color: c.primary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProductPage extends StatelessWidget {
  final Product product;
  final bool selecting;
  final List<Product> catalog;
  const ProductPage({
    super.key,
    required this.product,
    this.selecting = false,
    this.catalog = const [],
  });
  @override
  Widget build(BuildContext context) {
    final p = product, c = Theme.of(context).colorScheme;
    return AppPage(
      title: 'Product details',
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            height: 248,
            decoration: BoxDecoration(
              color: c.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: ProductShape(product: p),
          ),
          const SizedBox(height: 10),
          Text(
            'Dimension-based shape preview',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          Text(p.name, style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  money(p.price, p.country),
                  style: Theme.of(
                    context,
                  ).textTheme.headlineSmall?.copyWith(color: c.primary),
                ),
              ),
              StudioTag('${p.retailer} · ${p.country}'),
            ],
          ),
          const SectionTitle('Made to measure'),
          Text(p.sizeLabel, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            'Color: ${p.color}',
            style: TextStyle(color: c.onSurfaceVariant),
          ),
          if (!p.measured)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Some source dimensions are missing. Enter independently measured sizes before relying on the footprint.',
              ),
            ),
          const SectionTitle('Recorded product facts'),
          Text(
            'Retailer: ${p.retailer}\nMarket: ${p.country == 'IN' ? 'India' : 'United States'}\nPrice currency: ${p.currency}\nSource checked: ${p.checkedAt.split('T').first}',
          ),
          const SizedBox(height: 16),
          const Text(
            'Stock and postal delivery are unverified. Confirm the final price, appearance and delivery at the seller.',
          ),
          const SizedBox(height: 24),
          if (selecting)
            ActionButton(
              'Use this item',
              onPressed: () => Navigator.pop(context, p),
            ),
          ActionButton(
            'Find lowest listed price',
            secondary: selecting,
            onPressed: () =>
                openLowestPrice(context, p, catalog.isEmpty ? [p] : catalog),
          ),
          ActionButton(
            'View retailer',
            secondary: true,
            onPressed: () async {
              final uri = Uri.tryParse(p.url);
              if (uri == null ||
                  uri.scheme != 'https' ||
                  uri.host != 'www.ikea.com') {
                await inform(
                  context,
                  'Link unavailable',
                  'The source link could not be validated.',
                );
                return;
              }
              if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
                  context.mounted) {
                await inform(
                  context,
                  'Could not open retailer',
                  'Try again when a browser is available.',
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
