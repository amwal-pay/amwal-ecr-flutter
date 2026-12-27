import 'dart:async';
import 'dart:convert';

import 'package:amwal_ecr/amwal_ecr.dart';
import 'package:amwal_ecr/amwal_ecr_platform_interface.dart';
import 'package:amwal_ecr_example/data/terminal.dart';
import 'package:amwal_ecr_example/data/terminal_repository.dart';
import 'package:amwal_ecr_example/main.dart';
import 'package:amwal_ecr_example/ui/components/omr_symbol.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The example till, driven without a terminal.
///
/// The tests follow the Android example's flow, in its order: validate, resolve
/// the terminal, probe it, then send. That order is the behaviour — a till that
/// sends before probing makes a cashier wait through a failure that could have
/// been an immediate answer — so it is asserted rather than assumed.
void main() {
  late FakeEcrPlatform platform;
  late TerminalRepository repository;

  final Terminal registered = Terminal(
    serialNumber: 'P653200085189',
    name: 'Counter 1',
    ipAddress: '192.168.1.50',
    port: 9100,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'terminals': <String>[jsonEncode(registered.toJson())],
    });
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'wifi_secure_hash_key': '0123456789abcdef0123456789abcdef',
      'web_service_secure_hash_key': 'fedcba9876543210fedcba9876543210',
    });
    platform = FakeEcrPlatform();
    AmwalEcrPlatform.instance = platform;
    repository = TerminalRepository();
  });

  tearDown(() => repository.dispose());

  Future<void> pumpTill(WidgetTester tester) async {
    await tester.pumpWidget(ExampleTillApp(repository: repository));
    await tester.pumpAndSettle();
    // SelectedTerminalConfig resolves SharedPreferences asynchronously.
    for (int i = 0; i < 20; i++) {
      final Iterable<FilledButton> starts = tester.widgetList<FilledButton>(
        find.byKey(const Key('start'), skipOffstage: false),
      );
      if (starts.isNotEmpty && starts.first.onPressed != null) {
        await tester.ensureVisible(
          find.byKey(const Key('start'), skipOffstage: false),
        );
        await tester.pumpAndSettle();
        return;
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> scrollTo(WidgetTester tester, Key key) async {
    // ListView children below the fold are treated as offstage by default.
    await tester.ensureVisible(find.byKey(key, skipOffstage: false));
    await tester.pumpAndSettle();
  }

  Future<void> tapStart(WidgetTester tester) async {
    await scrollTo(tester, const Key('start'));
    await tester.tap(find.byKey(const Key('start')));
    await tester.pumpAndSettle();
  }

  Future<void> keyAmount(WidgetTester tester, String digits) async {
    await tester.enterText(find.byKey(const Key('amount')), digits);
    await tester.pumpAndSettle();
  }

  group('the order of the checks', () {
    testWidgets('the terminal is probed before anything is sent',
        (WidgetTester tester) async {
      platform.reachable = true;
      platform.result = _approved;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      // isReachable first, exactly as TransactionViewModel does it.
      expect(platform.sent, <String>['probeReachability', 'sale']);
    });

    testWidgets('an unreachable terminal sends nothing at all',
        (WidgetTester tester) async {
      platform.reachable = false;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(platform.sent, <String>['probeReachability']);
      expect(find.text('Not completed'), findsOneWidget);
      expect(
        find.textContaining('192.168.1.50:9100 is not reachable'),
        findsOneWidget,
      );
      expect(find.textContaining('Check:'), findsOneWidget);
      expect(
        find.textContaining('same Wi‑Fi network'),
        findsOneWidget,
      );
      expect(
        find.textContaining('try IP 127.0.0.1'),
        findsOneWidget,
      );
    });

    testWidgets('an invalid form is not sent, and says which field',
        (WidgetTester tester) async {
      await pumpTill(tester);

      // No amount keyed.
      await tapStart(tester);

      expect(platform.sent, isEmpty);
      expect(find.text('Required field'), findsOneWidget);
    });

    testWidgets('an amount below the minimum is refused before sending',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await keyAmount(tester, '5'); // 0.005, under the 0.010 floor

      await tapStart(tester);

      expect(platform.sent, isEmpty);
      expect(find.textContaining('minimum amount allowed is'), findsOneWidget);
    });

    testWidgets('a void with no receipt number is not sent',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await _chooseType(tester, 'Void');

      await tapStart(tester);

      expect(platform.sent, isEmpty);
      expect(
        find.text('Enter the receipt number of the transaction to act on'),
        findsOneWidget,
      );
    });
  });

  group('the amount field', () {
    testWidgets('renders keyed digits with the point drawn in',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await keyAmount(tester, '1234');

      // The operator keys 1234 and the field shows 1.234; there is no decimal
      // key, so two points cannot be keyed.
      expect(find.text('1.234'), findsOneWidget);
    });

    testWidgets('sends the amount in major units', (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(platform.lastAmount.toString(), '1.234');
    });

    testWidgets('is disabled for an operation that carries no amount',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await _chooseType(tester, 'Void');

      final TextField amount =
          tester.widget<TextField>(find.byKey(const Key('amount')));
      expect(amount.enabled, isFalse);
      expect(
        find.text("Uses the original transaction's amount"),
        findsOneWidget,
      );
    });
  });

  group('outcomes', () {
    testWidgets('an approval shows the amount and the card',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(find.text('Approved'), findsOneWidget);
      // By key: the amount reads the same as the digits still in the form
      // behind the dialog, and the currency now sits beside it as the symbol
      // the terminal draws rather than as the letters "OMR".
      expect(
        tester.widget<Text>(find.byKey(const Key('resultAmount'))).data,
        '1.234',
      );
      expect(find.byType(OmrSymbol), findsOneWidget);
      expect(find.text('543173xxxx5785'), findsOneWidget);
    });

    testWidgets('a partial approval names the difference to collect',
        (WidgetTester tester) async {
      platform.result = const EcrApproved(
        merchantReference: 'A1',
        amount: '0.500',
        responseCode: '00',
        rrn: 'R1',
        authCode: 'A1',
        maskedPan: '',
        partialApproval: true,
        requestedAmount: '2.000',
        raw: '{}',
      );

      await pumpTill(tester);
      await keyAmount(tester, '2000');
      await tapStart(tester);

      expect(find.text('Partially approved'), findsOneWidget);
      expect(
        find.textContaining('Only 0.500 of 2.000 was approved'),
        findsOneWidget,
      );
    });

    testWidgets('a decline shows the terminal\'s own reason',
        (WidgetTester tester) async {
      // Response code 96: the terminal already has a transaction running. The
      // till shows what the terminal said and nothing more — there is no retry
      // to offer, because nothing was attempted.
      platform.result = const EcrDeclined(
        merchantReference: 'A1',
        responseCode: '96',
        reason: 'A transaction is already in progress on this terminal',
        raw: '{}',
      );

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(find.text('Declined'), findsOneWidget);
      expect(
        find.text('A transaction is already in progress on this terminal'),
        findsOneWidget,
      );
    });

    testWidgets('a decline exposes the raw terminal JSON',
        (WidgetTester tester) async {
      platform.result = EcrDeclined(
        merchantReference: 'A1',
        responseCode: '51',
        reason: 'Declined',
        raw: '{"success":false,"message":"Declined","errorList":["Insufficient funds"]}',
      );

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(find.byKey(const Key('toggleRaw')), findsOneWidget);
      await tester.tap(find.byKey(const Key('toggleRaw')));
      await tester.pumpAndSettle();
      expect(find.textContaining('"errorList"'), findsOneWidget);
      expect(find.text('Insufficient funds'), findsOneWidget);
    });

    testWidgets('a lost answer reads as "Not completed", not as a decline',
        (WidgetTester tester) async {
      // The request went out and nothing came back, so the sale may well have
      // completed. Calling that a decline is how a cardholder gets charged
      // twice. The operator looks the transaction up from the form (by
      // reference) — the failure dialog itself only dismisses.
      platform.result = const EcrFailed(
        merchantReference: 'A1',
        failure: EcrTimeout('The terminal did not answer within 120s.'),
      );

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(find.text('Not completed'), findsOneWidget);
      expect(find.text('Declined'), findsNothing);
      expect(find.text('Outcome unknown'), findsNothing);
      expect(find.byKey(const Key('inquireByReference')), findsNothing);
    });

    testWidgets('an unreachable terminal reads as "Not completed"',
        (WidgetTester tester) async {
      platform.reachable = false;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(find.text('Not completed'), findsOneWidget);
      expect(find.text('Outcome unknown'), findsNothing);
      expect(find.byKey(const Key('inquireByReference')), findsNothing);
    });

    testWidgets('a lost answer the SDK already recovered shows what happened',
        (WidgetTester tester) async {
      // The SDK follows a lost answer with an inquiry of its own. Showing
      // "unknown" anyway, and asking the operator to repeat a question already
      // answered, would waste the recovery entirely.
      platform.result = EcrFailed(
        merchantReference: 'A1',
        failure: const EcrTimeout('The terminal did not answer within 120s.'),
        recovered: _found('Approved'),
      );

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Outcome unknown'), findsNothing);
      expect(find.text('Not completed'), findsNothing);
    });

    testWidgets('a receipt after a lookup by reference asks by the found stan',
        (WidgetTester tester) async {
      // The reason for looking up by reference is that there is no receipt
      // number to type. It comes back in what the inquiry found, and that is
      // what the receipt has to be asked for by.
      platform.inquiry = _found('Approved');
      platform.nextReceipt = const EcrReceiptReady(
        merchantReference: 'A1',
        url: 'https://receipts.example/1',
        raw: '{}',
      );

      await pumpTill(tester);
      await _chooseType(tester, 'Inquiry');
      await tester.tap(find.byKey(const Key('lookUpByReference')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('merchantReference')),
        'ORD-88231',
      );
      await tapStart(tester);

      await tester.tap(find.byKey(const Key('qrReceipt')));
      await tester.pumpAndSettle();

      expect(platform.lastReceiptNumber, _found('Approved').transaction.stan);
      expect(find.byKey(const Key('receiptQr')), findsOneWidget);
    });

    testWidgets('an inquiry can be keyed by reference instead of receipt number',
        (WidgetTester tester) async {
      platform.inquiry = _found('Approved');

      await pumpTill(tester);
      await _chooseType(tester, 'Inquiry');

      // The switch is offered for an inquiry, and only for an inquiry.
      expect(find.byKey(const Key('lookUpByReference')), findsOneWidget);
      expect(find.byKey(const Key('receiptNumber')), findsOneWidget);
      expect(find.byKey(const Key('merchantReference')), findsNothing);

      await tester.tap(find.byKey(const Key('lookUpByReference')));
      await tester.pumpAndSettle();

      // The receipt number gives way to the reference, and the date goes with
      // it: a reference is unique in its own right.
      expect(find.byKey(const Key('merchantReference')), findsOneWidget);
      expect(find.byKey(const Key('receiptNumber')), findsNothing);
      expect(find.byKey(const Key('originalDate')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('merchantReference')),
        'ORD-88231',
      );
      await tapStart(tester);

      expect(platform.sent, <String>['probeReachability', 'inquireByReference']);
      expect(platform.lastInquiredReference, 'ORD-88231');
      // This inquiry's own merchantReference stays blank (SDK generates).
      expect(platform.lastInquiryMerchantReference, '');
    });

    testWidgets('an inquiry by reference with no reference is not sent',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await _chooseType(tester, 'Inquiry');
      await tester.tap(find.byKey(const Key('lookUpByReference')));
      await tester.pumpAndSettle();

      await tapStart(tester);

      expect(platform.sent, isEmpty);
      expect(
        find.text('Enter the reference the transaction was sent with'),
        findsOneWidget,
      );
    });

    testWidgets('only an inquiry is offered the reference switch',
        (WidgetTester tester) async {
      await pumpTill(tester);

      for (final String type in <String>['Sale', 'Void', 'Refund']) {
        await _chooseType(tester, type);
        expect(
          find.byKey(const Key('lookUpByReference')),
          findsNothing,
          reason: '$type must not offer a lookup by reference',
        );
      }
    });

    testWidgets('a sale can be sent with an optional merchant reference',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await scrollTo(tester, const Key('saleMerchantReference'));
      await tester.enterText(
        find.byKey(const Key('saleMerchantReference')),
        'ORD-88231',
      );
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(platform.lastSaleMerchantReference, 'ORD-88231');
    });

    testWidgets('a sale carries the custom fields typed, in order',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await scrollTo(tester, const Key('addCustomField'));
      await tester.tap(find.byKey(const Key('addCustomField')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('addCustomField')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('customFieldLabel0')), 'Table');
      await tester.enterText(find.byKey(const Key('customFieldValue0')), '12');
      await tester.enterText(find.byKey(const Key('customFieldLabel1')), 'Waiter');
      await tester.enterText(find.byKey(const Key('customFieldValue1')), 'Ali');
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(platform.lastSaleCustomFields, const <EcrCustomField>[
        EcrCustomField(label: 'Table', value: '12'),
        EcrCustomField(label: 'Waiter', value: 'Ali'),
      ]);
      // Left on "Default (card screen)": no printAt.
      expect(platform.lastSalePrintAt, isNull);
    });

    testWidgets('one "shown on" choice goes with every field',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await scrollTo(tester, const Key('addCustomField'));
      await tester.tap(find.byKey(const Key('addCustomField')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('customFieldLabel0')), 'Table');
      await tester.enterText(find.byKey(const Key('customFieldValue0')), '12');
      await keyAmount(tester, '1234');
      await scrollTo(tester, const Key('customFieldsPrintAt'));
      await tester.tap(find.byKey(const Key('customFieldsPrintAt')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Both').last);
      await tester.pumpAndSettle();
      await tapStart(tester);

      expect(platform.lastSaleCustomFields, const <EcrCustomField>[
        EcrCustomField(label: 'Table', value: '12'),
      ]);
      expect(platform.lastSalePrintAt, EcrPrintAt.both);
    });

    testWidgets('a custom field that breaks a rule is not sent',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await scrollTo(tester, const Key('addCustomField'));
      await tester.tap(find.byKey(const Key('addCustomField')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('customFieldValue0')), '12');
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(platform.calls, isNot(contains('sale')));
      await scrollTo(tester, const Key('customFieldsError'));
      expect(find.text('Custom field 1: enter a label'), findsOneWidget);
    });

    testWidgets('only a sale offers custom fields',
        (WidgetTester tester) async {
      await pumpTill(tester);
      for (final String type in <String>['Void', 'Refund', 'Inquiry']) {
        await _chooseType(tester, type);
        expect(
          find.byKey(const Key('customFields'), skipOffstage: false),
          findsNothing,
          reason: type,
        );
      }
    });

    testWidgets('a sale with no merchant reference auto-generates on the SDK side',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(platform.lastSaleMerchantReference, '');
    });

    testWidgets('cancel abandons an in-flight operation',
        (WidgetTester tester) async {
      platform.holdSale = true;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await scrollTo(tester, const Key('start'));
      await tester.tap(find.byKey(const Key('start')));
      // Sale is held open — do not settle, or the test waits forever.
      Finder cancel = find.byKey(
        const Key('cancelOperation'),
        skipOffstage: false,
      );
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (cancel.evaluate().isNotEmpty) break;
      }

      expect(cancel, findsOneWidget);
      expect(
        find.byKey(const Key('operationCountdown'), skipOffstage: false),
        findsOneWidget,
      );

      await tester.ensureVisible(cancel);
      await tester.pump();
      await tester.tap(cancel);
      await tester.pumpAndSettle();

      expect(find.text('Not completed'), findsOneWidget);
      expect(find.text('Operation cancelled'), findsOneWidget);
    });

    testWidgets('a void hides the auth code, which it does not have',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await _chooseType(tester, 'Void');
      await tester.enterText(find.byKey(const Key('receiptNumber')), '215');
      await tapStart(tester);

      // A void reverses an authorisation rather than obtaining one; printing
      // the placeholder would read as an approval that never took place.
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Auth code'), findsNothing);
    });
  });

  group('inquiry', () {
    testWidgets('shows the transaction\'s own status, not the lookup\'s',
        (WidgetTester tester) async {
      platform.inquiry = _found('Declined');

      await pumpTill(tester);
      await _chooseType(tester, 'Inquiry');
      await tester.enterText(find.byKey(const Key('receiptNumber')), '208');
      await tapStart(tester);

      // The lookup succeeded. The transaction it found did not.
      expect(find.byKey(const Key('resultHeadline')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('resultHeadline'))).data,
        'Declined',
      );
      expect(find.text('000208'), findsOneWidget);
    });

    testWidgets('offers the receipt from the result it belongs to',
        (WidgetTester tester) async {
      platform.inquiry = _found('Approved');
      platform.nextReceipt = const EcrReceiptReady(
        merchantReference: 'A1',
        url: 'https://test.amwalpg.com/r/1',
        raw: '{}',
      );

      await pumpTill(tester);
      await _chooseType(tester, 'Inquiry');
      await tester.enterText(find.byKey(const Key('receiptNumber')), '208');
      await tapStart(tester);

      await tester.tap(find.byKey(const Key('qrReceipt')));
      await tester.pumpAndSettle();

      // The transaction is named by the inquiry's own request rather than
      // re-keyed, so the receipt asks about the same receipt number.
      expect(platform.sent, <String>['probeReachability', 'inquire', 'receipt']);
      expect(find.byKey(const Key('receiptQr')), findsOneWidget);
    });

    testWidgets('a lookup that found nothing is not an error',
        (WidgetTester tester) async {
      platform.inquiry = const EcrInquiryNotFound(
        merchantReference: 'A1',
        reason: 'No transactions found for the provided STAN and Terminal',
        raw: '{}',
      );

      await pumpTill(tester);
      await _chooseType(tester, 'Inquiry');
      await tester.enterText(find.byKey(const Key('receiptNumber')), '208');
      await tapStart(tester);

      expect(find.text('Not found'), findsOneWidget);
    });
  });

  group('sign-on', () {
    EcrSignOn permits(List<EcrTransactionType> types) => EcrSignOnAvailable(
          merchantReference: '',
          raw: '{}',
          capabilities: EcrTerminalCapabilities(
            available: true,
            transport: EcrTransport.wifi,
            terminalName: 'Front desk',
            permitted: <EcrPermittedTransaction>[
              for (final EcrTransactionType type in types)
                EcrPermittedTransaction(type: type),
            ],
          ),
        );

    testWidgets('selecting a terminal asks what it will accept',
        (WidgetTester tester) async {
      platform.signOnAnswer = permits(<EcrTransactionType>[
        EcrTransactionType.sale,
        EcrTransactionType.inquiry,
      ]);

      await pumpTill(tester);

      expect(platform.calls, contains('signOn'));
      expect(find.text('Terminal ready · wifi · Front desk'), findsOneWidget);
      expect(find.text('Sale · Inquiry'), findsOneWidget);
    });

    testWidgets('the transaction types narrow to what the terminal permits',
        (WidgetTester tester) async {
      platform.signOnAnswer = permits(<EcrTransactionType>[
        EcrTransactionType.sale,
        EcrTransactionType.inquiry,
      ]);

      await pumpTill(tester);
      await _openTypeMenu(tester);
      await tester.pumpAndSettle();

      // Wi-Fi supports void, so Void stays even when sign-on left it out.
      expect(find.text('Void'), findsWidgets);
      expect(find.text('Refund'), findsNothing);
      expect(find.text('Inquiry'), findsWidgets);
    });

    testWidgets('a terminal that does not answer leaves the whole menu',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await _openTypeMenu(tester);
      await tester.pumpAndSettle();

      // Not a terminal that permits nothing — one that has not said.
      expect(find.text('Void'), findsWidgets);
      expect(find.text('Refund'), findsWidgets);
    });

    testWidgets('a terminal that cannot serve says why',
        (WidgetTester tester) async {
      platform.signOnAnswer = const EcrSignOnUnavailable(
        merchantReference: '',
        reason: 'Terminal is mid-transaction',
        capabilities: EcrTerminalCapabilities(),
        raw: '{}',
      );

      await pumpTill(tester);

      expect(find.text('Terminal not ready'), findsOneWidget);
      expect(find.text('Terminal is mid-transaction'), findsOneWidget);
    });

    testWidgets('closing the result leaves the terminal\'s receipt alone',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);

      await tester.tap(find.byKey(const Key('dismissResult')));
      await tester.pumpAndSettle();

      expect(platform.calls, isNot(contains('closeReceipt')));
    });

    testWidgets('Close receipt puts the terminal\'s receipt away',
        (WidgetTester tester) async {
      platform.result = _approved;

      await pumpTill(tester);
      await keyAmount(tester, '1234');
      await tapStart(tester);
      expect(platform.calls, isNot(contains('closeReceipt')));

      await tester.tap(find.byKey(const Key('closeTerminalReceipt')));
      await tester.pumpAndSettle();

      expect(platform.calls.last, 'closeReceipt');
      expect(find.text('Terminal is back on its idle screen'), findsOneWidget);
      // The result stays up for the cashier until they close it themselves.
      expect(find.byKey(const Key('dismissResult')), findsOneWidget);
    });

    testWidgets('Manual settlement asks first, and Cancel sends nothing',
        (WidgetTester tester) async {
      await pumpTill(tester);

      await tester.ensureVisible(find.byKey(const Key('manualSettlement')));
      await tester.tap(find.byKey(const Key('manualSettlement')));
      await tester.pumpAndSettle();
      expect(find.text('Manual settlement'), findsWidgets);

      await tester.tap(find.byKey(const Key('manualSettlementCancel')));
      await tester.pumpAndSettle();

      expect(platform.calls, isNot(contains('settlement')));
    });

    testWidgets('a confirmed settlement shows the batch it closed',
        (WidgetTester tester) async {
      await pumpTill(tester);

      await tester.ensureVisible(find.byKey(const Key('manualSettlement')));
      await tester.tap(find.byKey(const Key('manualSettlement')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('manualSettlementConfirm')));
      await tester.pumpAndSettle();

      expect(platform.calls.last, 'settlement');
      expect(find.text('Settled'), findsOneWidget);
      expect(find.text('Batch 00000007 is closed'), findsOneWidget);
      expect(find.text('Sales × 3'), findsOneWidget);
      expect(find.text('14.750'), findsOneWidget);
    });

    testWidgets('the terminals list shows nothing until Check is pressed',
        (WidgetTester tester) async {
      platform.signOnAnswer = permits(<EcrTransactionType>[
        EcrTransactionType.sale,
      ]);

      await pumpTill(tester);
      platform.calls.clear();

      await tester.tap(find.byKey(const Key('terminals')));
      await tester.pumpAndSettle();
      expect(platform.calls, isEmpty);

      await scrollTo(tester, const Key('check-P653200085189'));
      await tester.tap(find.byKey(const Key('check-P653200085189')));
      await tester.pumpAndSettle();

      expect(platform.calls, <String>['signOn']);
      expect(
        find.textContaining('terminal reports wifi', skipOffstage: false),
        findsOneWidget,
      );
    });
  });

  group('terminals', () {
    testWidgets('with none registered, nothing can be started',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      FlutterSecureStorage.setMockInitialValues(<String, String>{
      'wifi_secure_hash_key': '0123456789abcdef0123456789abcdef',
      'web_service_secure_hash_key': 'fedcba9876543210fedcba9876543210',
    });
      final TerminalRepository empty = TerminalRepository();
      addTearDown(empty.dispose);

      await tester.pumpWidget(ExampleTillApp(repository: empty));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('noTerminals')), findsOneWidget);
      final FilledButton start =
          tester.widget<FilledButton>(find.byKey(const Key('start')));
      expect(start.onPressed, isNull);
    });

    testWidgets('a registered terminal is offered by name and serial',
        (WidgetTester tester) async {
      await pumpTill(tester);

      expect(find.text('Counter 1 (P653200085189)'), findsOneWidget);
    });

    testWidgets('the terminals screen lists what is registered',
        (WidgetTester tester) async {
      await pumpTill(tester);

      await tester.tap(find.byKey(const Key('terminals')));
      await tester.pumpAndSettle();
      await scrollTo(tester, const Key('terminal-P653200085189'));

      expect(find.text('Counter 1', skipOffstage: false), findsOneWidget);
      // Transaction screen (under the route) and the list tile both mention the
      // address, so match "at least one" rather than exactly one.
      expect(
        find.textContaining('192.168.1.50:9100', skipOffstage: false),
        findsWidgets,
      );
      expect(find.byKey(const Key('terminal-P653200085189')), findsOneWidget);
      expect(find.textContaining('Wi‑Fi / USB cable settings'), findsOneWidget);
      expect(find.textContaining('Web Service settings'), findsOneWidget);
    });

    testWidgets('a terminal is added with name, serial, address and port',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await tester.tap(find.byKey(const Key('terminals')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('addTerminal')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('terminalName')), 'Counter 2');
      await tester.enterText(
        find.byKey(const Key('serialNumber')),
        'P653200085190',
      );
      await tester.enterText(find.byKey(const Key('ipAddress')), '192.168.1.51');
      await tester.enterText(find.byKey(const Key('port')), '9100');
      await scrollTo(tester, const Key('saveTerminal'));
      await tester.tap(find.byKey(const Key('saveTerminal')));
      await tester.pumpAndSettle();

      expect(
        find.text('Counter 2', skipOffstage: false),
        findsWidgets,
      );
    });

    testWidgets('a bad address is refused with the same rules as Android',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await tester.tap(find.byKey(const Key('terminals')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('addTerminal')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('terminalName')), 'Counter 2');
      await tester.enterText(find.byKey(const Key('serialNumber')), 'X1');
      await tester.enterText(find.byKey(const Key('ipAddress')), '999.1.1.1');
      await tester.enterText(find.byKey(const Key('port')), '70000');
      await scrollTo(tester, const Key('saveTerminal'));
      await tester.tap(find.byKey(const Key('saveTerminal')));
      await tester.pumpAndSettle();

      expect(
        find.text('Enter a valid IPv4 address, for example 192.168.1.50'),
        findsOneWidget,
      );
      expect(find.text('Port must be between 1 and 65535'), findsOneWidget);
    });

    testWidgets('a serial number already registered is refused',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await tester.tap(find.byKey(const Key('terminals')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('addTerminal')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('terminalName')), 'Duplicate');
      await tester.enterText(
        find.byKey(const Key('serialNumber')),
        'P653200085189',
      );
      await tester.enterText(find.byKey(const Key('ipAddress')), '192.168.1.52');
      await tester.enterText(find.byKey(const Key('port')), '9100');
      await scrollTo(tester, const Key('saveTerminal'));
      await tester.tap(find.byKey(const Key('saveTerminal')));
      await tester.pumpAndSettle();

      // Two entries for one terminal, or one pointing at the wrong address, is
      // worse than a save that did not happen.
      expect(
        find.textContaining('is already registered'),
        findsOneWidget,
      );
    });

    testWidgets('USB cable mode hides address fields and lists as USB cable',
        (WidgetTester tester) async {
      await pumpTill(tester);
      await tester.tap(find.byKey(const Key('terminals')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('addTerminal')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ecrMode')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USB Cable').last);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ipAddress')), findsNothing);
      expect(find.byKey(const Key('port')), findsNothing);
      expect(
        find.textContaining('Connect the till to the terminal with a USB cable'),
        findsOneWidget,
      );

      await tester.enterText(find.byKey(const Key('terminalName')), 'USB Counter');
      await tester.enterText(
        find.byKey(const Key('serialNumber')),
        'P653200085191',
      );
      await scrollTo(tester, const Key('saveTerminal'));
      await tester.tap(find.byKey(const Key('saveTerminal')));
      await tester.pumpAndSettle();

      expect(find.text('USB Counter', skipOffstage: false), findsOneWidget);
      expect(find.textContaining('USB cable', skipOffstage: false), findsWidgets);
    });

    testWidgets('an unreachable USB cable terminal sends nothing',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'terminals': <String>[
          jsonEncode(Terminal(
            serialNumber: 'USB1',
            name: 'Cable 1',
            ecrMode: 1,
          ).toJson()),
        ],
      });
      FlutterSecureStorage.setMockInitialValues(<String, String>{
      'wifi_secure_hash_key': '0123456789abcdef0123456789abcdef',
      'web_service_secure_hash_key': 'fedcba9876543210fedcba9876543210',
    });
      final TerminalRepository usbRepo = TerminalRepository();
      addTearDown(usbRepo.dispose);
      platform.reachable = false;

      await tester.pumpWidget(ExampleTillApp(repository: usbRepo));
      await tester.pumpAndSettle();
      for (int i = 0; i < 20; i++) {
        final Iterable<FilledButton> starts = tester.widgetList<FilledButton>(
          find.byKey(const Key('start'), skipOffstage: false),
        );
        if (starts.isNotEmpty && starts.first.onPressed != null) break;
        await tester.pump(const Duration(milliseconds: 50));
      }
      await keyAmount(tester, '1234');
      await tapStart(tester);

      expect(platform.sent, <String>['probeReachability']);
      expect(find.textContaining('USB cable is not reachable'), findsOneWidget);
      expect(find.textContaining('USB host (OTG)'), findsOneWidget);
    });
  });
}

const EcrApproved _approved = EcrApproved(
  merchantReference: 'A1B2C3D4E5F6',
  amount: '1.234',
  responseCode: '00',
  rrn: '622113155340',
  authCode: '517842',
  maskedPan: '543173xxxx5785',
  partialApproval: false,
  requestedAmount: '',
  raw: '{"approved":true}',
);

EcrInquiryFound _found(String status) => EcrInquiryFound(
      merchantReference: 'B1',
      transaction: EcrTransaction(
        transactionId: 'e970c800',
        stan: '000208',
        type: 'Purchase',
        status: status,
        amount: '0.258',
        totalAmount: '0.258',
        currency: 'OMR',
        transactionTime: '2026-08-09T16:58:16',
        maskedPan: '543173******5785',
        cardHolderName: '',
        rrn: 'R1',
        authCode: '',
        batchId: '00000003',
        terminalId: '31629',
        isRefunded: false,
        canVoid: true,
        canRefund: true,
      ),
      raw: '{}',
    );

/// Picks a transaction type from the dropdown.
Future<void> _chooseType(WidgetTester tester, String label) async {
  await _openTypeMenu(tester);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

/// A terminal that answers whatever the test tells it to.
final class FakeEcrPlatform extends AmwalEcrPlatform {
  bool reachable = true;

  /// When true, [sale] never completes until the Completer is completed.
  bool holdSale = false;
  Completer<EcrResult>? heldSale;

  EcrResult result = const EcrFailed(
    merchantReference: '',
    failure: EcrUnreachable('nothing configured'),
  );

  EcrInquiry inquiry = const EcrInquiryNotFound(
    merchantReference: '',
    reason: 'nothing configured',
    raw: '{}',
  );

  EcrReceipt nextReceipt = const EcrReceiptUnavailable(
    merchantReference: '',
    reason: 'nothing configured',
    raw: '{}',
  );

  final List<String> calls = <String>[];

  /// What the till sent, leaving out the two calls that only read or tidy.
  ///
  /// A sign-on asks the terminal what it permits and a close-receipt puts its
  /// screen away; neither moves money, and the order tests are about what a
  /// till sends and when, not about how often it asks.
  List<String> get sent => calls
      .where((String call) => call != 'signOn' && call != 'closeReceipt')
      .toList();

  /// What the terminal says when asked what it will accept.
  EcrSignOn signOnAnswer = const EcrSignOnFailed(
    merchantReference: '',
    failure: EcrUnreachable('nothing configured'),
  );

  /// What the last money-moving call carried, in major units.
  Object? lastAmount;

  /// The reference the last inquiry-by-reference asked about.
  String? lastInquiredReference;

  /// The merchant reference the last sale was sent with.
  String? lastSaleMerchantReference;
  List<EcrCustomField>? lastSaleCustomFields;
  EcrPrintAt? lastSalePrintAt;

  /// The merchant reference on the last inquiry-by-reference call.
  String? lastInquiryMerchantReference;

  /// The receipt number the last receipt request asked by.
  String? lastReceiptNumber;

  @override
  Future<bool> isReachable(EcrRequest request) async {
    return (await probeReachability(request)).reachable;
  }

  @override
  Future<EcrReachability> probeReachability(EcrRequest request) async {
    calls.add('probeReachability');
    final bool usb = request.transport == EcrTransport.usbCable;
    return EcrReachability(
      reachable: reachable,
      host: request.host,
      port: usb ? 0 : request.config.port,
      endpoint: usb ? 'USB cable' : null,
      error: reachable ? null : 'unreachable',
    );
  }

  @override
  Future<EcrResult> sale(EcrRequest request) async {
    calls.add('sale');
    lastAmount = request.amount;
    lastSaleMerchantReference = request.merchantReference;
    lastSaleCustomFields = request.customFields;
    lastSalePrintAt = request.printAt;
    if (holdSale) {
      heldSale = Completer<EcrResult>();
      return heldSale!.future;
    }
    return result;
  }

  @override
  Future<EcrResult> voidTransaction(EcrRequest request) async {
    calls.add('void');
    return result;
  }

  @override
  Future<EcrResult> refund(EcrRequest request) async {
    calls.add('refund');
    lastAmount = request.amount;
    return result;
  }

  @override
  Future<EcrInquiry> inquire(EcrRequest request) async {
    calls.add('inquire');
    return inquiry;
  }

  @override
  Future<EcrInquiry> inquireByReference(EcrRequest request) async {
    calls.add('inquireByReference');
    lastInquiredReference = request.originalMerchantReference;
    lastInquiryMerchantReference = request.merchantReference;
    return inquiry;
  }

  @override
  Future<EcrReceipt> receipt(EcrRequest request) async {
    calls.add('receipt');
    lastReceiptNumber = request.receiptNumber;
    return nextReceipt;
  }

  @override
  Future<EcrSignOn> signOn(EcrRequest request) async {
    calls.add('signOn');
    return signOnAnswer;
  }

  @override
  Future<EcrReceiptClosed> closeReceipt(EcrRequest request) async {
    calls.add('closeReceipt');
    return EcrReceiptClosedIdle(
      merchantReference: request.merchantReference,
      raw: '{}',
    );
  }

  @override
  Future<EcrSettlement> settlement(EcrRequest request) async {
    calls.add('settlement');
    return EcrSettlementSettled(
      merchantReference: request.merchantReference,
      batchId: '00000007',
      currency: 'OMR',
      startTime: '20261020080000',
      endTime: '20261020130509',
      totalTransactions: 4,
      netAmount: '12.500',
      totals: const <String, EcrSettlementTotal>{
        'SALE': EcrSettlementTotal(count: 3, amount: '14.750'),
        'REFUND': EcrSettlementTotal(count: 1, amount: '2.250'),
        'VOID': EcrSettlementTotal(count: 0, amount: '0.000'),
        'PRE_AUTH': EcrSettlementTotal(count: 0, amount: '0.000'),
        'CAPTURE': EcrSettlementTotal(count: 0, amount: '0.000'),
      },
      raw: '{}',
    );
  }

  @override
  Future<EcrPrintOutcome> printReceipt(EcrRequest request) async {
    calls.add('printReceipt');
    return EcrPrintOutcome.failed('not configured');
  }

  @override
  Future<bool> cancel(String operationId) async => false;
}

/// Opens the transaction type dropdown.
///
/// The form is a lazy list: once it is scrolled down — to Start, or by the
/// terminal's status card growing — the dropdown at the top is no longer
/// built, so it is scrolled back into view first.
Future<void> _openTypeMenu(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const Key('transactionType')),
    -200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.byKey(const Key('transactionType')));
}
