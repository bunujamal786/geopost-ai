import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/delivery_repository.dart';
import '../../delivery/maps_handoff.dart';
import '../../delivery/parcel_search.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'delivery_widgets.dart';

/// Search today's assigned parcels (r5 item 2). Local only; phone = last 4
/// digits only; full numbers are never shown or searched.
class DeliverySearchScreen extends StatefulWidget {
  const DeliverySearchScreen({super.key, required this.delivery, this.initialScope = SearchIn.all});

  final DeliveryRepository delivery;
  final SearchIn initialScope;

  static const notInList = 'Not in the list? Ask your hub to assign it.';
  static const noMatch = 'No parcels match';

  @override
  State<DeliverySearchScreen> createState() => _DeliverySearchScreenState();
}

class _DeliverySearchScreenState extends State<DeliverySearchScreen> {
  final _query = TextEditingController();
  late SearchIn _scope = widget.initialScope;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _back() => context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList);

  @override
  Widget build(BuildContext context) {
    final result = searchParcels(widget.delivery.jobs, _query.text, _scope);
    final typed = normalizeQuery(_query.text).isNotEmpty;
    final n = result.hits.length;
    return Scaffold(
      backgroundColor: GeoColors.paper,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeoSizes.screenGutter, 16, GeoSizes.screenGutter, 24),
          children: [
            Row(
              children: [
                GeoBackButton(onPressed: _back, label: 'Back to deliveries'),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 56,
                    child: TextField(
                      key: const ValueKey('search-field'),
                      controller: _query,
                      autofocus: true,
                      // Customer names and numbers: no autofill, no keyboard learning.
                      enableSuggestions: false,
                      autocorrect: false,
                      enableIMEPersonalizedLearning: false,
                      textInputAction: TextInputAction.search,
                      keyboardType: _scope == SearchIn.phone ? TextInputType.number : TextInputType.text,
                      style: GeoText.input,
                      decoration: const InputDecoration(
                        hintText: 'Search parcels',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('SEARCH IN', style: GeoText.eyebrow),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in SearchIn.values)
                  SelectChip(label: s.label, selected: _scope == s, onSelected: () => setState(() => _scope = s)),
              ],
            ),
            const SizedBox(height: 10),
            Text(_scope.hint, key: const ValueKey('search-hint'), style: GeoText.note),
            const SizedBox(height: 16),
            if (result.message != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: GeoColors.amberBg, borderRadius: BorderRadius.circular(GeoRadii.field)),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: GeoColors.amberFg),
                    const SizedBox(width: 10),
                    Expanded(child: Text(result.message!, style: GeoText.body.copyWith(color: GeoColors.amberFg, fontSize: 14.5))),
                  ],
                ),
              )
            else if (typed && n == 0) ...[
              const SizedBox(height: 12),
              const Icon(Icons.search_off, size: 32, color: GeoColors.text),
              const SizedBox(height: 8),
              Text(DeliverySearchScreen.noMatch, textAlign: TextAlign.center, style: GeoText.title.copyWith(fontSize: 24)),
              const SizedBox(height: 16),
              PrimaryPillButton(
                label: 'Scan the label instead',
                icon: Icons.document_scanner_outlined,
                height: GeoSizes.mainButtonHeight,
                onPressed: () => context.push(AppRoutes.scanLabel),
              ),
            ] else if (typed) ...[
              Text(n == 1 ? '1 PARCEL MATCHES' : '$n PARCELS MATCH', style: GeoText.eyebrow),
              const SizedBox(height: 8),
              for (final hit in result.hits) ...[
                _HitCard(
                  hit: hit,
                  distance: roundedDistance(widget.delivery.metersTo(hit.job)),
                  onTap: hit.job.isOpen ? () => context.push(AppRoutes.deliveryHouse(hit.job.id)) : null,
                ),
                const SizedBox(height: 10),
              ],
            ],
            const SizedBox(height: 16),
            const LockNote(DeliverySearchScreen.notInList),
          ],
        ),
      ),
    );
  }
}

class _HitCard extends StatelessWidget {
  const _HitCard({required this.hit, required this.distance, required this.onTap});

  final ParcelHit hit;
  final String distance;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final j = hit.job;
    final chips = [
      for (final m in MatchedOn.values)
        if (hit.matched.contains(m)) 'Matched: ${m.label}',
      if (j.phoneLast4.isNotEmpty) 'Phone ends ${j.phoneLast4}',
      j.kind,
    ];
    return Semantics(
      button: onTap != null,
      label: '${j.houseName}. ${j.addressLine}. $distance. ${chips.join('. ')}${j.isOpen ? '' : '. ${jobStatusLabel(j.status)}'}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: GeoColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GeoRadii.tile),
          side: const BorderSide(color: GeoColors.stone),
        ),
        child: InkWell(
          key: ValueKey('hit-${j.id}'),
          borderRadius: BorderRadius.circular(GeoRadii.tile),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(j.houseName, style: GeoText.label.copyWith(fontSize: 16)),
                          Text(j.addressLine, style: GeoText.note),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(distance, style: GeoText.label.copyWith(fontSize: 14)),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in chips)
                      ToneChip(
                        label: c,
                        tone: c.startsWith('Matched') ? ChipTone.green : ChipTone.neutral,
                        icon: c.startsWith('Matched') ? Icons.check : null,
                      ),
                    if (!j.isOpen) JobStatusChip(j.status),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
