import 'package:edveo/features/student/fees/fees_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('owed sums unpaid lines; a missing outstanding falls back to amount − paid', () {
    final plan = FeePlan.fromJson({
      'item_title': 'NEET batch',
      'total_amount_cents': 3000000,
      'steps': [
        {'sort_order': 0, 'amount_cents': 1000000, 'paid_amount_cents': 1000000, 'status': 'paid'},
        {'sort_order': 1, 'amount_cents': 1000000, 'paid_amount_cents': 400000, 'status': 'overdue'},
        {'sort_order': 2, 'amount_cents': 1000000, 'outstanding_cents': 1000000, 'status': 'pending'},
      ],
    });
    final fees = Fees(currency: 'INR', totalPaidCents: 1400000, plans: [plan], payments: const []);

    expect(plan.steps[1].outstandingCents, 600000);
    expect(plan.steps[1].partPaid, isTrue);
    expect(fees.owedCents, 1600000);
    expect(fees.overdueCount, 1);
  });

  test('money shows paise only when there are some', () {
    expect(money(12500000, 'INR'), '₹1,25,000');
    expect(money(125050, 'INR'), '₹1,250.50');
  });
}
