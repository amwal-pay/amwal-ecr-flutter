import 'package:amwal_ecr/amwal_ecr.dart';
import 'package:amwal_ecr_example/ui/transaction/transaction_form.dart';
import 'package:amwal_ecr_example/ui/transaction/transaction_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TransactionFormState sale merchant reference', () {
    test('blank reference is allowed and sent as empty', () {
      final (TransactionFormState form, TransactionRequest? request) =
          TransactionFormState(
        amountDigits: '1234',
        merchantReference: '   ',
      ).validated('TW1');

      expect(form.errors.merchantReference, isNull);
      expect(request?.merchantReference, '');
    });

    test('provided reference is trimmed onto the request', () {
      final (TransactionFormState form, TransactionRequest? request) =
          TransactionFormState(
        amountDigits: '1234',
        merchantReference: '  ORD-88231  ',
      ).validated('TW1');

      expect(form.errors.merchantReference, isNull);
      expect(request?.merchantReference, 'ORD-88231');
    });

    test('invalid reference is refused before sending', () {
      final (TransactionFormState form, TransactionRequest? request) =
          TransactionFormState(
        merchantReference: 'bad ref',
      ).validated('TW1');

      expect(form.errors.merchantReference, isNotNull);
      expect(request, isNull);
    });

    test('merchant reference field is sale-only', () {
      expect(TransactionFormState().showMerchantReference, isTrue);
      expect(
        TransactionFormState(type: EcrTransactionType.voidTransaction)
            .showMerchantReference,
        isFalse,
      );
    });

    test('inquiry by reference keeps merchantReference blank for this inquiry',
        () {
      final (TransactionFormState form, TransactionRequest? request) =
          TransactionFormState(
        type: EcrTransactionType.inquiry,
        lookUpByReference: true,
        originalReference: 'ORD-88231',
      ).validated('TW1');

      expect(form.errors.any, isFalse);
      expect(request?.originalReference, 'ORD-88231');
      // Blank → SDK generates this inquiry's own id. Copying the original
      // broke Hub correlation (both wire fields identical).
      expect(request?.merchantReference, '');
    });
  });
  group('TransactionFormState sale custom fields', () {
    TransactionFormState saleWith(List<EcrCustomField> fields) =>
        TransactionFormState(amountDigits: '1500', customFields: fields);

    test('are sent in order, labels trimmed, values as typed', () {
      final (TransactionFormState form, TransactionRequest? request) =
          saleWith(const <EcrCustomField>[
        EcrCustomField(label: ' Waiter ', value: 'Ali'),
        EcrCustomField(label: 'Table', value: ' 12 '),
      ]).validated('TW1');

      expect(form.errors.customFields, isNull);
      expect(request?.customFields, const <EcrCustomField>[
        EcrCustomField(label: 'Waiter', value: 'Ali'),
        EcrCustomField(label: 'Table', value: ' 12 '),
      ]);
    });

    test('labels may repeat', () {
      final (TransactionFormState form, TransactionRequest? request) =
          saleWith(const <EcrCustomField>[
        EcrCustomField(label: 'Table', value: '1'),
        EcrCustomField(label: 'Table ', value: '2'),
      ]).validated('TW1');

      expect(form.errors.customFields, isNull);
      expect(request?.customFields, const <EcrCustomField>[
        EcrCustomField(label: 'Table', value: '1'),
        EcrCustomField(label: 'Table', value: '2'),
      ]);
    });

    test('one printAt is sent for all of them; unset stays unset', () {
      final TransactionFormState form = saleWith(const <EcrCustomField>[
        EcrCustomField(label: 'A', value: '1'),
        EcrCustomField(label: 'B', value: '2'),
      ]);
      expect(form.validated('TW1').$2?.printAt, isNull);
      for (final EcrPrintAt printAt in EcrPrintAt.values) {
        expect(
          form.copyWith(printAt: printAt).validated('TW1').$2?.printAt,
          printAt,
        );
      }
      // copyWith leaves it alone unless asked, and can set it back to null.
      final TransactionFormState both = form.copyWith(printAt: EcrPrintAt.both);
      expect(both.copyWith(amountDigits: '1').printAt, EcrPrintAt.both);
      expect(both.copyWith(printAt: null).printAt, isNull);
    });

    test('printAt is not sent without fields', () {
      final (_, TransactionRequest? request) = TransactionFormState(
        amountDigits: '1500',
        printAt: EcrPrintAt.receipt,
      ).validated('TW1');
      expect(request?.customFields, isEmpty);
      expect(request?.printAt, isNull);
    });

    test('blank rows are skipped; none filled sends none', () {
      final (TransactionFormState form, TransactionRequest? request) =
          saleWith(const <EcrCustomField>[
        EcrCustomField(label: '  ', value: ''),
      ]).validated('TW1');

      expect(form.errors.customFields, isNull);
      expect(request?.customFields, isEmpty);
    });

    test('an empty value is allowed', () {
      final (_, TransactionRequest? request) = saleWith(
        const <EcrCustomField>[EcrCustomField(label: 'Note', value: '')],
      ).validated('TW1');

      expect(request?.customFields, hasLength(1));
    });

    test('a value with no label is refused, naming the row', () {
      final (TransactionFormState form, TransactionRequest? request) =
          saleWith(const <EcrCustomField>[
        EcrCustomField(label: 'Table', value: '12'),
        EcrCustomField(label: '', value: 'Ali'),
      ]).validated('TW1');

      expect(form.errors.customFields, startsWith('Custom field 2'));
      expect(request, isNull);
    });

    test('the plugin rules are refused before sending', () {
      for (final List<EcrCustomField> bad in <List<EcrCustomField>>[
        <EcrCustomField>[EcrCustomField(label: 'x' * 51, value: '1')],
        <EcrCustomField>[EcrCustomField(label: 'Note', value: 'y' * 251)],
        const <EcrCustomField>[EcrCustomField(label: 'a&b', value: '1')],
        const <EcrCustomField>[EcrCustomField(label: 'Note', value: 'a=b')],
        const <EcrCustomField>[EcrCustomField(label: 'Note', value: 'a\nb')],
        <EcrCustomField>[
          for (int i = 0; i < 11; i++)
            EcrCustomField(label: 'L$i', value: '$i'),
        ],
      ]) {
        final (TransactionFormState form, TransactionRequest? request) =
            saleWith(bad).validated('TW1');
        expect(form.errors.customFields, isNotNull, reason: '$bad');
        expect(request, isNull, reason: '$bad');
      }
    });

    test('are a sale\'s only', () {
      expect(TransactionFormState().showCustomFields, isTrue);
      expect(
        TransactionFormState(type: EcrTransactionType.refund).showCustomFields,
        isFalse,
      );
      final (_, TransactionRequest? request) = TransactionFormState(
        type: EcrTransactionType.voidTransaction,
        receiptNumber: '12',
        customFields: const <EcrCustomField>[
          EcrCustomField(label: 'Table', value: '12'),
        ],
      ).validated('TW1');
      expect(request?.customFields, isEmpty);
    });

    test('are not sent, nor checked, for an app-to-app terminal', () {
      final (TransactionFormState form, TransactionRequest? request) =
          saleWith(const <EcrCustomField>[
        EcrCustomField(label: 'a&b', value: '1'),
      ]).validated('TW1', allowCustomFields: false);

      expect(form.errors.customFields, isNull);
      expect(request?.customFields, isEmpty);
    });

    test('at most ten rows can be added', () {
      expect(saleWith(const <EcrCustomField>[]).canAddCustomField, isTrue);
      expect(
        saleWith(<EcrCustomField>[
          for (int i = 0; i < 10; i++) EcrCustomField(label: 'L$i', value: ''),
        ]).canAddCustomField,
        isFalse,
      );
    });
  });
}
