import 'package:amwal_ecr/amwal_ecr.dart';
import 'package:amwal_ecr/amwal_ecr_platform_interface.dart';
import 'package:amwal_ecr/src/dart_io/ecr_message.dart';
import 'package:amwal_ecr/src/dart_io/secure_hash.dart';
import 'package:amwal_ecr/src/dart_io/web_service/ecr_web_service_message.dart';
import 'package:amwal_ecr/src/dart_io/web_service_secure_hash.dart';
import 'package:flutter_test/flutter_test.dart';

import 'platform/fake_host.dart';
import 'support/ecr_test_configs.dart';

/// `receiptTimeout`: how long the terminal keeps a result screen up. Whole
/// seconds, 1 to 60, on sale, void, refund and settlement; checked before
/// anything is sent, and sent as a JSON number that the signature covers.
void main() {
  late FakeEcrHost host;

  setUp(() => host = FakeEcrHost());
  tearDown(() => host.dispose());

  EcrTerminal terminal() => EcrTerminal(
        host: '192.168.1.50',
        serialNumber: 'P653200085189',
        config: EcrConfig(),
      );

  test('the limits are 1 to 60 seconds, 15 by default', () {
    expect(EcrReceiptTimeout.minSeconds, 1);
    expect(EcrReceiptTimeout.maxSeconds, 60);
    expect(EcrReceiptTimeout.defaultSeconds, 15);
  });

  group('across the channel', () {
    test('every operation with a result screen carries it as an int', () async {
      host
        ..answer(EcrMethods.sale, approvedPayload())
        ..answer(EcrMethods.voidTransaction, approvedPayload())
        ..answer(EcrMethods.refund, approvedPayload());

      await terminal().sale(EcrAmount.parse('1.500'), receiptTimeout: 30);
      await terminal().voidTransaction('24', receiptTimeout: 1);
      await terminal().refund(
        EcrAmount.parse('1.000'),
        receiptNumber: '24',
        transactionDate: '20261214',
        receiptTimeout: 60,
      );

      expect(host.argumentValues(EcrArgs.receiptTimeout), <Object?>[30, 1, 60]);
    });

    test('settlement carries it too', () async {
      host.answer(EcrMethods.settlement, null);

      await terminal().settlement(receiptTimeout: 45).catchError(
            (Object _) => const EcrSettlementFailed(
              merchantReference: '',
              failure: EcrMalformed('ignored'),
            ),
          );

      expect(host.argumentsOf(EcrMethods.settlement)[EcrArgs.receiptTimeout], 45);
    });

    test('is null when left out, so the terminal keeps its default', () async {
      host.answer(EcrMethods.sale, approvedPayload());

      await terminal().sale(EcrAmount.parse('1.500'));

      expect(host.argumentsOf(EcrMethods.sale)[EcrArgs.receiptTimeout], isNull);
    });

    test('out of range is refused before anything is sent', () {
      final EcrTerminal t = terminal();
      for (final int bad in <int>[0, -5, 61, 1 << 40]) {
        expect(
          () => t.sale(EcrAmount.parse('1.500'), receiptTimeout: bad),
          throwsA(isA<EcrArgumentError>()),
          reason: '$bad',
        );
      }
      expect(
        () => t.voidTransaction('24', receiptTimeout: 0),
        throwsA(isA<EcrArgumentError>()),
      );
      expect(
        () => t.settlement(receiptTimeout: 61),
        throwsA(isA<EcrArgumentError>()),
      );
      expect(host.calls, isEmpty);
    });
  });

  group('on the Wi-Fi / USB wire', () {
    EcrMessage build(EcrTransactionType type, int? seconds) => EcrMessage.build(
          type: type,
          config: EcrTestConfigs.lan,
          terminalSerial: 'P653200085189',
          amount: type.requiresAmount ? EcrAmount.parse('1.500') : null,
          originalStan: type.requiresOriginalStan ? '24' : '',
          originalDate: type.requiresOriginalDate ? '20261214' : '',
          merchantReference: 'ORD-1',
          receiptTimeout: seconds,
        );

    test('is a JSON number on every type with a result screen', () {
      for (final EcrTransactionType type in <EcrTransactionType>[
        EcrTransactionType.sale,
        EcrTransactionType.voidTransaction,
        EcrTransactionType.refund,
        EcrTransactionType.settlement,
      ]) {
        expect(build(type, 30).json['receiptTimeout'], 30, reason: type.name);
      }
    });

    test('no other type carries it, and null leaves the key out', () {
      expect(
        build(EcrTransactionType.inquiry, 30).json.containsKey('receiptTimeout'),
        isFalse,
      );
      expect(
        build(EcrTransactionType.sale, null).json.containsKey('receiptTimeout'),
        isFalse,
      );
    });

    test('is signed as its digits', () {
      final Map<String, Object?> json = build(EcrTransactionType.sale, 30).json;
      expect(SecureHash.compose(json), contains('receiptTimeout=30'));
      expect(SecureHash.verify(json, EcrTestConfigs.lan.secureHashKey), isTrue);
      expect(
        SecureHash.verify(
          <String, Object?>{...json, 'receiptTimeout': 31},
          EcrTestConfigs.lan.secureHashKey,
        ),
        isFalse,
      );
    });
  });

  group('on the Web Service body', () {
    const String key = EcrTestConfigs.SECURE_HASH_KEY_WEBSERVICE;

    // The backend accepts an out-of-range value and silently drops it, so the
    // body builder itself must refuse one, whoever calls it.
    test('the body builder refuses out of range itself', () {
      for (final int bad in <int>[0, -1, 61]) {
        for (final EcrTransactionType type in <EcrTransactionType>[
          EcrTransactionType.sale,
          EcrTransactionType.settlement,
        ]) {
          expect(
            () => EcrWebServiceMessage.build(
              type: type,
              merchantId: 13593,
              terminalId: 742001,
              terminalSerial: 'TW1',
              secureHashKey: key,
              amountMinorUnits: 1500,
              merchantReference: 'ORD-1',
              receiptTimeout: bad,
            ),
            throwsA(isA<EcrArgumentError>()),
            reason: '$bad on ${type.name}',
          );
        }
      }
    });

    test('sale, void, refund and settle carry it as signed text', () {
      for (final EcrTransactionType type in <EcrTransactionType>[
        EcrTransactionType.sale,
        EcrTransactionType.voidTransaction,
        EcrTransactionType.refund,
        EcrTransactionType.settlement,
      ]) {
        final (_, Map<String, Object?> body) = EcrWebServiceMessage.build(
          type: type,
          merchantId: 13593,
          terminalId: 742001,
          terminalSerial: 'TW1',
          secureHashKey: key,
          amountMinorUnits: 1500,
          stan: '24',
          originalTransactionDate: '20261214',
          merchantReference: 'ORD-1',
          receiptTimeout: 30,
        );
        // Text on Web Service: the Hub's DTO takes a string.
        expect(body['receiptTimeout'], '30', reason: type.name);
        expect(
          body[WebServiceSecureHash.field],
          WebServiceSecureHash.signBody(body, key),
          reason: type.name,
        );
      }
    });

    test('is left out when null', () {
      final (_, Map<String, Object?> body) = EcrWebServiceMessage.build(
        type: EcrTransactionType.sale,
        merchantId: 13593,
        terminalId: 742001,
        terminalSerial: 'TW1',
        secureHashKey: key,
        amountMinorUnits: 1500,
      );
      expect(body.containsKey('receiptTimeout'), isFalse);
    });
  });
}
