import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import 'fees_data.dart';

// Ported from edufill-app/lib/features/fees/fees_screen.dart.

const _muted = Color(0xFF53627B);
const _red = Color(0xFFDC2626);
const _redSoft = Color(0xFFFEE2E2);
const _orange = Color(0xFFB45309);
const _orangeSoft = Color(0xFFFEF3C7);
const _green = Color(0xFF15803D);
const _greenSoft = Color(0xFFDCFCE7);

final _day = DateFormat('d MMM yyyy');

TextStyle _bold([Color color = workspaceInk]) => TextStyle(fontWeight: FontWeight.w700, color: color);
const _small = TextStyle(fontSize: 12.5, color: _muted, height: 1.4);

/// Fees & payments, to read only: what is due, each fee plan's schedule, and every payment on
/// record. Paying happens at the institute's office, never in the app.
class FeesScreen extends ConsumerWidget {
  const FeesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final institute = ref.watch(currentMeProvider)?.tenant.name ?? 'your institute';
    return Scaffold(
      backgroundColor: workspaceBackground,
      appBar: AppBar(title: const Text('Fees & payments')),
      body: WorkspaceState<Fees>(
        value: ref.watch(feesProvider),
        onRetry: () => ref.invalidate(feesProvider),
        builder: (f) {
          if (f.plans.isEmpty && f.payments.isEmpty) {
            return const WorkspaceEmpty(
              icon: Icons.receipt_long_outlined,
              title: 'No fees yet',
              message: 'Fees the institute sets for you, and your payments, show here.',
            );
          }
          return RefreshIndicator(
            onRefresh: () => ref.refresh(feesProvider.future).catchError((_) => f),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _Summary(fees: f),
                if (f.owedCents > 0) ...[
                  const SizedBox(height: 12),
                  WorkspaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('How to pay', style: _bold()),
                        const SizedBox(height: 6),
                        Text(
                          'Fees are not paid in this app. Pay at the $institute office, or ask them to '
                          'confirm a recent transfer. Keep your name and instalment details ready.',
                          style: _small,
                        ),
                      ],
                    ),
                  ),
                ],
                for (final p in f.plans) ...[
                  const SizedBox(height: 18),
                  _PlanCard(plan: p, currency: f.currency),
                ],
                if (f.payments.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  const Text('Payments', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  WorkspaceCard(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Column(
                      children: [
                        for (final (i, t) in f.payments.indexed) ...[
                          if (i > 0) const Divider(height: 1),
                          _PaymentRow(payment: t),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.fees});

  final Fees fees;

  @override
  Widget build(BuildContext context) {
    final owed = fees.owedCents;
    final overdue = fees.overdueCount;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: overdue > 0 ? _redSoft : (owed > 0 ? _orangeSoft : _greenSoft),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            owed > 0 ? 'TO PAY' : 'ALL PAID',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .8, color: _muted),
          ),
          const SizedBox(height: 8),
          Text(
            money(owed, fees.currency),
            style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: overdue > 0 ? _red : workspaceInk),
          ),
          if (overdue > 0)
            Text('$overdue ${overdue == 1 ? 'payment is' : 'payments are'} overdue', style: _bold(_red)),
          const SizedBox(height: 6),
          Text('Paid so far: ${money(fees.totalPaidCents, fees.currency)}', style: _small),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.currency});

  final FeePlan plan;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final paid = plan.steps.where((s) => s.paid).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(plan.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(
          plan.recurring
              ? 'Monthly fee · ${money(plan.owedCents, currency)} due'
              : '${money(plan.totalCents, currency)} in ${plan.steps.where((s) => !s.lateFee).length} instalments · $paid paid',
          style: _small,
        ),
        const SizedBox(height: 10),
        WorkspaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (final (i, s) in plan.steps.indexed) ...[
                if (i > 0) const Divider(height: 1),
                _StepRow(step: s, plan: plan, currency: currency),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.plan, required this.currency});

  final FeeStep step;
  final FeePlan plan;
  final String currency;

  String get _label {
    if (step.lateFee) return 'Late fee';
    if (plan.recurring && step.periodStart != null) return DateFormat('MMMM yyyy').format(step.periodStart!);
    return 'Instalment ${step.number}';
  }

  @override
  Widget build(BuildContext context) {
    final s = step;
    final (chip, color, background) = s.paid
        ? ('Paid', _green, _greenSoft)
        : s.overdue
        ? ('Overdue', _red, _redSoft)
        : s.partPaid
        ? ('Part paid', _orange, _orangeSoft)
        : ('Due', _orange, _orangeSoft);
    final when = s.paid && s.paidAt != null
        ? 'Paid ${_day.format(s.paidAt!)}'
        : (s.due != null ? 'Due ${_day.format(s.due!)}' : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_label, style: _bold()),
                Text(
                  [
                    s.paid || !s.partPaid
                        ? money(s.amountCents, currency)
                        : '${money(s.outstandingCents, currency)} left of ${money(s.amountCents, currency)}',
                    ?when,
                  ].join(' · '),
                  style: _small,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
            child: Text(chip, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.payment});

  final FeePayment payment;

  @override
  Widget build(BuildContext context) {
    final p = payment;
    final how = p.waived
        ? 'Waived'
        : !p.paid
        ? 'Not completed'
        : p.online
        ? 'Paid online'
        : (p.offlineMethod != null ? 'Paid by ${p.offlineMethod!.replaceAll('_', ' ')}' : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.description, style: _bold(), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(
                  [
                    if (p.at != null) _day.format(p.at!),
                    ?how,
                    if (p.receiptNumber != null) 'Receipt ${p.receiptNumber}',
                  ].join(' · '),
                  style: _small,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            money(p.amountCents, p.currency),
            style: TextStyle(fontWeight: FontWeight.w800, color: p.paid || p.waived ? workspaceInk : _muted),
          ),
        ],
      ),
    );
  }
}
