import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../../courses/data/providers/student_courses_providers.dart';
import '../../workspace/data/workspace_repository.dart';

/// Buying a course in the app (user decision, 10 Dec 2026): a free course joins at once; Android
/// pays with the academy's Razorpay, the same order the website makes; iPhone pays through Apple,
/// as the App Store requires, with the server choosing the price level (edveo_tier_499).
Future<void> buyCourse(
  BuildContext context,
  WidgetRef ref, {
  required int courseId,
  required String title,
  required bool isFree,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final repo = ref.read(workspaceRepositoryProvider);
  try {
    if (isFree) {
      await repo.post(
        '/api/tenant/enrollments/courses/$courseId/enroll',
        const {},
        requestKey: newRequestKey(),
      );
      _opened(ref, messenger);
    } else if (!kIsWeb && Platform.isIOS) {
      if (!context.mounted) return;
      await _buyWithApple(context, ref, courseId, title);
    } else {
      await _buyWithRazorpay(ref, messenger, courseId, title);
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
  }
}

void _opened(WidgetRef ref, ScaffoldMessengerState messenger) {
  ref.invalidate(discoveryProvider);
  ref.invalidate(studentAllCoursesProvider);
  ref.invalidate(learnerCoursesProvider);
  messenger.showSnackBar(
    const SnackBar(
      content: Text('You’re enrolled. The course is in My Learning.'),
    ),
  );
}

// ── Android: Razorpay ────────────────────────────────────────────────────────

const _payments = '/api/tenant/student/payments/course-purchase';

Future<void> _buyWithRazorpay(
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  int courseId,
  String title,
) async {
  final repo = ref.read(workspaceRepositoryProvider);
  final order = jsonMap(
    (await repo.post('$_payments/initiate', {'course_id': courseId}))['data'],
  );
  // A coupon or offer worth the whole price: the server has already enrolled the student.
  if (order['checkout_type'] == 'free_enrollment') {
    return _opened(ref, messenger);
  }
  final key = jsonText(order['key_id']);
  final orderId = jsonText(
    order['razorpay_order_id'],
    jsonText(order['external_order_id']),
  );
  if (order['checkout_type'] != 'razorpay' || key.isEmpty || orderId.isEmpty) {
    throw const FormatException(
      'This academy’s payment method can’t be used in the app yet. Please contact your academy.',
    );
  }

  final me = ref.read(currentMeProvider);
  final done = Completer<PaymentSuccessResponse?>();
  final razorpay = Razorpay()
    ..on(
      Razorpay.EVENT_PAYMENT_SUCCESS,
      (PaymentSuccessResponse r) => done.complete(r),
    )
    ..on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
      done.completeError(
        FormatException(
          r.code == Razorpay.PAYMENT_CANCELLED
              ? 'Payment cancelled.'
              : (r.message?.isNotEmpty == true
                    ? r.message!
                    : 'The payment didn’t go through.'),
        ),
      );
    })
    // A wallet app took over; its result reaches the server through Razorpay's webhook.
    ..on(Razorpay.EVENT_EXTERNAL_WALLET, (_) => done.complete(null));
  try {
    razorpay.open({
      'key': key,
      'order_id': orderId,
      'amount': jsonInt(order['amount']),
      'currency': jsonText(order['currency'], 'INR'),
      'name': me?.tenant.name ?? 'Course payment',
      'description': title,
      'prefill': {if (me != null && me.email.isNotEmpty) 'email': me.email},
    });
    final paid = await done.future;
    if (paid == null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Finish paying in your wallet app. Access opens when the payment arrives.',
          ),
        ),
      );
      return;
    }
    try {
      await repo.post('$_payments/verify', {
        'course_id': courseId,
        'razorpay_order_id': paid.orderId ?? orderId,
        'razorpay_payment_id': paid.paymentId,
        'razorpay_signature': paid.signature,
      });
    } on Object {
      // Razorpay already took the money: whatever went wrong confirming it, never invite a second
      // payment. Razorpay's webhook still gives access.
      ref.invalidate(discoveryProvider);
      ref.invalidate(studentAllCoursesProvider);
      ref.invalidate(learnerCoursesProvider);
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Payment received. Access opens in a few minutes; please don’t pay again. '
            'If it doesn’t, contact your academy.',
          ),
        ),
      );
      return;
    }
    _opened(ref, messenger);
  } finally {
    razorpay.clear();
  }
}

// ── iPhone: Apple in-app purchase ────────────────────────────────────────────

const _store = '/api/mobile/student/store-purchases';

Future<void> _buyWithApple(
  BuildContext context,
  WidgetRef ref,
  int courseId,
  String title,
) async {
  final begun = jsonMap(
    (await ref.read(workspaceRepositoryProvider).post('$_store/begin', {
      'course_id': courseId,
    }))['data'],
  );
  final productId = jsonText(begun['product_id']);
  final account = jsonText(begun['account_id']);
  if (productId.isEmpty || account.isEmpty) {
    throw const FormatException(
      'Buying isn’t available right now. Try again later.',
    );
  }
  if (!await InAppPurchase.instance.isAvailable()) {
    throw const FormatException(
      'The App Store isn’t available right now. Try again later.',
    );
  }
  final found = await InAppPurchase.instance.queryProductDetails({productId});
  final product = found.productDetails.firstOrNull;
  if (product == null) {
    throw const FormatException(
      'This course can’t be bought on iPhone yet. Please contact your academy.',
    );
  }
  if (!context.mounted) return;
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(product.price),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Buy'),
        ),
      ],
    ),
  );
  if (yes != true) return;
  // The result arrives on ApplePurchases' listener, kept alive by ApplePurchaseListener.
  await InAppPurchase.instance.buyConsumable(
    // Apple keeps this; the server reads the course back out of it.
    purchaseParam: PurchaseParam(
      productDetails: product,
      applicationUserName: account,
    ),
    autoConsume: false,
  );
}

/// Listens to the App Store while a student is signed in, so a purchase whose answer was lost
/// (no internet, app closed) is redeemed the next time the app opens. Apple repeats unfinished
/// purchases by itself.
final applePurchasesProvider = Provider.autoDispose<ApplePurchases>((ref) {
  ref.watch(currentMeProvider.select((me) => me?.id));
  final purchases = ApplePurchases(ref);
  ref.onDispose(purchases.dispose);
  return purchases;
});

class ApplePurchases {
  ApplePurchases(this._ref) {
    if (kIsWeb || !Platform.isIOS) return;
    _updates = InAppPurchase.instance.purchaseStream.listen((list) async {
      for (final p in list) {
        await _handle(p);
      }
    });
  }

  final Ref _ref;
  StreamSubscription<List<PurchaseDetails>>? _updates;
  bool _disposed = false;

  /// What happened to a purchase, for the screen to say.
  final message = ValueNotifier<String?>(null);

  Future<void> _handle(PurchaseDetails p) async {
    if (!p.productID.startsWith('edveo_tier_')) return;
    switch (p.status) {
      case PurchaseStatus.pending:
        _say(
          'Your payment is being processed. Access opens when Apple confirms it.',
        );
      case PurchaseStatus.canceled:
      case PurchaseStatus.error:
        if (p.pendingCompletePurchase) {
          await InAppPurchase.instance.completePurchase(p);
        }
        if (p.status == PurchaseStatus.error) {
          _say(p.error?.message ?? 'The purchase didn’t go through.');
        }
      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
        try {
          await _ref.read(workspaceRepositoryProvider).post('$_store/redeem', {
            'store': 'app_store',
            'product_id': p.productID,
            'token': p.purchaseID,
          });
          if (p.pendingCompletePurchase) {
            await InAppPurchase.instance.completePurchase(p);
          }
          if (_disposed) return;
          _ref.invalidate(discoveryProvider);
          _ref.invalidate(studentAllCoursesProvider);
          _ref.invalidate(learnerCoursesProvider);
          _say('Payment received. The course is in My Learning.');
        } catch (e) {
          final status = e is DioException ? e.response?.statusCode : null;
          // A refusal (not sign-in, not a server fault) won't change on a retry: finish it with
          // Apple, or the same price level can't be bought again while it sits unfinished.
          if (status != null && status >= 400 && status < 500 && status != 401 && status != 429) {
            if (p.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(p);
            _say(
              '${friendlyError(e)} Your payment is recorded with Apple: please contact your academy to open the course.',
            );
            return;
          }
          // No internet or a server fault: not finished with Apple, so it comes back and is tried again.
          _say('Payment was made, but access isn’t open yet. Please don’t pay again: the app will keep trying.');
        }
    }
  }

  void _say(String text) {
    if (_disposed) return;
    message.value = null;
    message.value = text;
  }

  void dispose() {
    _disposed = true;
    _updates?.cancel();
    message.dispose();
  }
}

/// Keeps the App Store listener running under the student shell and shows what it reports.
class ApplePurchaseListener extends ConsumerStatefulWidget {
  const ApplePurchaseListener({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<ApplePurchaseListener> createState() =>
      _ApplePurchaseListenerState();
}

class _ApplePurchaseListenerState extends ConsumerState<ApplePurchaseListener> {
  ApplePurchases? _heard;

  void _show() {
    final text = _heard?.message.value;
    if (text != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final purchases = ref.watch(applePurchasesProvider);
    if (!identical(purchases, _heard)) {
      _heard = purchases;
      purchases.message.addListener(_show);
    }
    return widget.child;
  }
}
