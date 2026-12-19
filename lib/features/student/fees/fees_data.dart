import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../courses/data/course_detail_data.dart' show J, studentDioProvider;

// Ported from edufill-app/lib/features/fees/fees_data.dart, without paying: fees are shown,
// never paid, in the app. Same endpoints as the website's My fees page.
const _base = '/api/tenant/student/payments/fees';

DateTime? _date(Object? v) {
  final s = J.strOrNull(v);
  if (s == null) return null;
  return DateTime.tryParse(s.contains('T') ? s : s.replaceFirst(' ', 'T'))?.toLocal();
}

/// Cents as money: ₹1,25,000 or ₹1,250.50 (paise only when there are some).
String money(int cents, String currency) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: currency == 'INR' ? '₹' : '$currency ',
  decimalDigits: cents % 100 == 0 ? 0 : 2,
).format(cents / 100);

/// One line of a fee plan: an instalment, a month of a monthly fee, or a late fee.
class FeeStep {
  FeeStep.fromJson(Map<String, dynamic> j)
    : lateFee = j['late_fee_charge_id'] != null,
      number = J.integer(j['sort_order']) + 1,
      amountCents = J.integer(j['amount_cents']),
      paidCents = J.integer(j['paid_amount_cents']),
      // Missing must not read as 0 (= paid): fall back to what the line says is left.
      outstandingCents =
          J.intOrNull(j['outstanding_cents']) ??
          max(0, J.integer(j['amount_cents']) - J.integer(j['paid_amount_cents'])),
      due = _date(j['due_date']),
      status = J.str(j['status'], 'pending'),
      paidAt = _date(j['paid_at']),
      periodStart = _date(j['period_start']);

  final bool lateFee;
  final int number;
  final int amountCents;
  final int paidCents;

  /// What is still owed: the balance of a part-paid line.
  final int outstandingCents;
  final DateTime? due;

  /// pending · overdue · paid (waived lines come through as paid).
  final String status;
  final DateTime? paidAt;

  /// Monthly fees: the month this line bills.
  final DateTime? periodStart;

  bool get paid => status == 'paid' || outstandingCents == 0;
  bool get overdue => status == 'overdue';
  bool get partPaid => !paid && paidCents > 0;
}

/// A course, batch or package being paid in parts.
class FeePlan {
  FeePlan.fromJson(Map<String, dynamic> j)
    : title = J.str(j['item_title'], 'Fees'),
      totalCents = J.integer(j['total_amount_cents']),
      recurring = J.boolean(j['is_recurring']),
      steps = J.list(j['steps']).map(FeeStep.fromJson).toList();

  final String title;
  final int totalCents;
  final bool recurring;
  final List<FeeStep> steps;

  int get owedCents => steps.where((s) => !s.paid).fold(0, (sum, s) => sum + s.outstandingCents);
}

/// A payment the institute has on record: online, at the office, or waived.
class FeePayment {
  FeePayment.fromJson(Map<String, dynamic> j)
    : description = J.str(j['description'], 'Fee payment'),
      amountCents = J.integer(j['amount_cents']),
      currency = J.str(j['currency'], 'INR'),
      status = J.str(j['status']),
      waived = J.boolean(j['is_waived']),
      online = J.str(j['fee_gateway']).isNotEmpty && J.strOrNull(j['offline_method']) == null,
      offlineMethod = J.strOrNull(j['offline_method']),
      receiptNumber = J.strOrNull(j['receipt_number']),
      at = _date(j['completed_at']);

  final String description;
  final int amountCents;
  final String currency;
  final String status;
  final bool waived;
  final bool online;
  final String? offlineMethod;
  final String? receiptNumber;
  final DateTime? at;

  bool get paid => status == 'paid';
}

class Fees {
  const Fees({required this.currency, required this.totalPaidCents, required this.plans, required this.payments});

  final String currency;
  final int totalPaidCents;
  final List<FeePlan> plans;
  final List<FeePayment> payments;

  int get owedCents => plans.fold(0, (sum, p) => sum + p.owedCents);
  int get overdueCount => [for (final p in plans) ...p.steps.where((s) => !s.paid && s.overdue)].length;
}

/// The student's fees, as the website's My fees page shows them.
final feesProvider = FutureProvider.autoDispose<Fees>((ref) async {
  final dio = ref.read(studentDioProvider);
  Future<Object?> get(String path, [Map<String, dynamic>? query]) async =>
      J.map((await dio.get<Object?>('$_base$path', queryParameters: query)).data)['data'];
  final (summary, plans, payments) = await (
    get('/summary'),
    get('/installments'),
    get('/transactions', {'per_page': 50}),
  ).wait;
  final s = J.map(summary);
  return Fees(
    currency: J.str(s['currency'], 'INR'),
    totalPaidCents: J.integer(s['total_paid_cents']),
    plans: J.list(J.map(plans)['installment_orders']).map(FeePlan.fromJson).where((p) => p.steps.isNotEmpty).toList(),
    payments: J.list(payments).map(FeePayment.fromJson).toList(),
  );
});
