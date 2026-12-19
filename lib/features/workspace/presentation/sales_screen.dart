import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/links.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../data/workspace_repository.dart';
import 'records_screen.dart';

class SalesScreen extends ConsumerWidget {
  const SalesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);
    final settlement = me?.hasCapability('billing.view') == true;
    final receipts = _Receipts(currency: me?.currency ?? 'INR');
    if (!settlement) return receipts;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Sales & payments'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Receipts'),
              Tab(text: 'Settlements'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            receipts,
            RecordsScreen(
              title: 'Managed payments',
              path: '/api/tenant/emp/ledger',
              emptyMessage:
                  'Managed-payment transactions appear here when customers pay through Edveo.',
              itemBuilder: (_, row) => WorkspaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      NumberFormat.simpleCurrency(
                        name: jsonText(row['currency'], me?.currency ?? 'INR'),
                      ).format(jsonInt(row['gross_amount_cents']) / 100),
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Status: ${jsonText(row['status']).replaceAll('_', ' ')}',
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Net receivable: ${NumberFormat.simpleCurrency(name: jsonText(row['currency'], me?.currency ?? 'INR')).format(jsonInt(row['tenant_receivable_cents']) / 100)}',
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

class _Receipts extends ConsumerWidget {
  const _Receipts({required this.currency});
  final String currency;
  @override
  Widget build(BuildContext context, WidgetRef ref) => RecordsScreen(
    title: 'Payment receipts',
    path: '/api/tenant/receipts',
    emptyMessage: 'Your accessible payment receipts will appear here.',
    itemBuilder: (context, row) => WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            jsonText(row['receipt_number'], 'Receipt'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            NumberFormat.simpleCurrency(
              name: currency,
            ).format(jsonInt(row['amount_cents']) / 100),
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 23),
          ),
          Text(jsonText(row['type']).replaceAll('_', ' ')),
          if (row['status'] == 'ready')
            TextButton.icon(
              onPressed: () async {
                try {
                  final data = await ref
                      .read(workspaceRepositoryProvider)
                      .data('/api/tenant/receipts/${jsonInt(row['id'])}');
                  final url = jsonText(data['download_url']);
                  if (context.mounted) await openExternal(context, url);
                } catch (e) {
                  if (context.mounted) showWorkspaceError(context, e);
                }
              },
              icon: const Icon(Icons.download_outlined),
              label: const Text('Open receipt'),
            ),
        ],
      ),
    ),
  );
}
