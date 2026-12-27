import 'package:amwal_ecr/amwal_ecr.dart';
import 'package:amwal_ecr/src/dart_io/ecr_environment_urls.dart';
import 'package:amwal_ecr/src/dart_io/web_service/ecr_web_service_http.dart';
import 'package:amwal_ecr/src/dart_io/web_service/ecr_web_service_message.dart';
import 'package:amwal_ecr/src/dart_io/web_service/web_service_ecr_client.dart';
import 'package:amwal_ecr/src/dart_io/web_service_secure_hash.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EcrWebServiceMessage', () {
    test('inquiry by STAN leaves originalMerchantReference empty', () {
      final (String, Map<String, Object?>) built = EcrWebServiceMessage.build(
        type: EcrTransactionType.inquiry,
        merchantId: 8899,
        terminalId: 999,
        terminalSerial: 'QQW',
        secureHashKey: '',
        stan: '13',
        originalTransactionDate: '20260826',
        merchantReference: '0B574EB48120',
        transactionDateTime: '20260826120654',
      );

      expect(built.$1, '0B574EB48120');
      expect(built.$2['stan'], '000013');
      expect(built.$2['originalMerchantReference'], '');
      expect(built.$2['originalTerminalId'], 999);
      expect(built.$2['requestDateTime'], '20260826120654');
      expect(built.$2['transactionDateTime'], '20260826120654');
    });

    test('inquiry by reference sets originalMerchantReference', () {
      final (String, Map<String, Object?>) built = EcrWebServiceMessage.build(
        type: EcrTransactionType.inquiry,
        merchantId: 8899,
        terminalId: 999,
        terminalSerial: 'QQW',
        secureHashKey: '',
        stan: '',
        originalTransactionDate: '20260826',
        originalMerchantReference: 'ORD-88231ABC',
        merchantReference: 'INQ-NEW-REF01',
        transactionDateTime: '20260826120654',
      );

      expect(built.$1, 'INQ-NEW-REF01');
      expect(built.$2['stan'], '');
      expect(built.$2['originalMerchantReference'], 'ORD-88231ABC');
      expect(built.$2['originalTerminalId'], 999);
      expect(built.$2['requestDateTime'], '20260826120654');
    });

    test('void carries originalMerchantReference and originalTerminalId', () {
      final (String, Map<String, Object?>) built = EcrWebServiceMessage.build(
        type: EcrTransactionType.voidTransaction,
        merchantId: 8899,
        terminalId: 999,
        terminalSerial: 'QQW',
        secureHashKey: '',
        stan: '8',
        merchantReference: '77619797A075',
        transactionDateTime: '20260826120107',
      );

      expect(built.$2['stan'], '000008');
      expect(built.$2['originalMerchantReference'], '77619797A075');
      expect(built.$2['originalTerminalId'], 999);
      expect(built.$2['requestDateTime'], '20260826120107');
    });

    test('close receipt names the sale and omits messageType and currency', () {
      final (String, Map<String, Object?>) built = EcrWebServiceMessage.build(
        type: EcrTransactionType.closeReceipt,
        merchantId: 13593,
        terminalId: 126706,
        terminalSerial: 'P653200101973',
        secureHashKey: '',
        ecrId: 'ECR01',
        merchantReference: 'AC4C243243C6A7C5',
        originalMerchantReference: 'BB13726B7E261874',
        transactionDateTime: '20261014113326',
      );

      expect(built.$1, 'AC4C243243C6A7C5');
      expect(built.$2.containsKey('messageType'), isFalse);
      expect(built.$2.containsKey('currencyCode'), isFalse);
      expect(built.$2, <String, Object?>{
        'version': 1,
        'merchantId': 13593,
        'terminalId': 126706,
        'terminalSerial': 'P653200101973',
        'ecrId': 'ECR01',
        'merchantReference': 'AC4C243243C6A7C5',
        'transactionDateTime': '20261014113326',
        'requestDateTime': '20261014113326',
        'originalMerchantReference': 'BB13726B7E261874',
      });
    });

    test('settle is identity only, with no messageType and no amount', () {
      final (String, Map<String, Object?>) built = EcrWebServiceMessage.build(
        type: EcrTransactionType.settlement,
        merchantId: 13593,
        terminalId: 126706,
        terminalSerial: 'P653200101973',
        secureHashKey: '',
        currencyCode: '512',
        ecrId: 'ECR01',
        merchantReference: 'SET01',
        transactionDateTime: '20261026120000',
      );

      expect(built.$1, 'SET01');
      expect(built.$2.containsKey('messageType'), isFalse);
      expect(built.$2.containsKey('amount'), isFalse);
      expect(built.$2, <String, Object?>{
        'version': 1,
        'merchantId': 13593,
        'terminalId': 126706,
        'terminalSerial': 'P653200101973',
        'ecrId': 'ECR01',
        'merchantReference': 'SET01',
        'currencyCode': '512',
        'transactionDateTime': '20261026120000',
        'requestDateTime': '20261026120000',
      });
    });

    (String, Map<String, Object?>) wsBuild(
      EcrTransactionType type, {
      List<EcrCustomField> customFields = const <EcrCustomField>[
        EcrCustomField(label: 'Table', value: '12'),
        EcrCustomField(label: 'Waiter', value: 'Ali'),
      ],
      EcrPrintAt? printAt = EcrPrintAt.cardScreen,
      String secureHashKey = '',
    }) =>
        EcrWebServiceMessage.build(
          type: type,
          merchantId: 8899,
          terminalId: 999,
          terminalSerial: 'QQW',
          secureHashKey: secureHashKey,
          amountMinorUnits: 1500,
          stan: '8',
          originalTransactionDate: '20260826',
          merchantReference: 'ORD-1001',
          transactionDateTime: '20260826120654',
          customFields: customFields,
          printAt: printAt,
        );

    test('sale carries customField as an ordered JSON object string', () {
      expect(
        wsBuild(EcrTransactionType.sale).$2['customField'],
        '{"printAt":1,"fields":[{"label":"Table","value":"12"},{"label":"Waiter","value":"Ali"}]}',
      );
    });

    test('sale with no custom fields leaves the key out, printAt or not', () {
      expect(
        wsBuild(
          EcrTransactionType.sale,
          customFields: const <EcrCustomField>[],
        ).$2.containsKey('customField'),
        isFalse,
      );
      // printAt travels inside customField only: never a top-level key.
      expect(wsBuild(EcrTransactionType.sale).$2.containsKey('printAt'), isFalse);
    });

    test('sale with no printAt sends only the fields', () {
      expect(
        wsBuild(EcrTransactionType.sale, printAt: null).$2['customField'],
        '{"fields":[{"label":"Table","value":"12"},{"label":"Waiter","value":"Ali"}]}',
      );
    });

    test('customField is a sale\'s only', () {
      for (final EcrTransactionType type in <EcrTransactionType>[
        EcrTransactionType.refund,
        EcrTransactionType.voidTransaction,
        EcrTransactionType.inquiry,
        EcrTransactionType.settlement,
      ]) {
        expect(
          wsBuild(type).$2.containsKey('customField'),
          isFalse,
          reason: type.name,
        );
      }
    });

    test('customField is covered by secureHashValue', () {
      const String key =
          'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
      final Map<String, Object?> body =
          wsBuild(EcrTransactionType.sale, secureHashKey: key).$2;
      expect(
        WebServiceSecureHash.payloadString(body),
        contains('customField={"printAt":1,"fields":[{"label":"Table","value":"12"},{"label":"Waiter","value":"Ali"}]}'),
      );
      expect(
        body[WebServiceSecureHash.field],
        WebServiceSecureHash.signBody(body, key),
      );
      final Map<String, Object?> tampered = Map<String, Object?>.of(body)
        ..['customField'] = '{"printAt":1,"fields":[{"label":"Table","value":"13"},{"label":"Waiter","value":"Ali"}]}';
      expect(
        WebServiceSecureHash.signBody(tampered, key),
        isNot(body[WebServiceSecureHash.field]),
      );
    });

    test('requestDateTime always equals transactionDateTime', () {
      final (String, Map<String, Object?>) built = EcrWebServiceMessage.build(
        type: EcrTransactionType.sale,
        merchantId: 8899,
        terminalId: 999,
        terminalSerial: 'QQW',
        secureHashKey: '',
        amountMinorUnits: 1000,
        now: DateTime(2026, 8, 26, 12, 6, 54),
      );
      expect(built.$2['transactionDateTime'], '20260826120654');
      expect(built.$2['requestDateTime'], built.$2['transactionDateTime']);
    });
  });

  group('EcrEnvironmentUrls', () {
    test('UAT origin uses the current host', () {
      expect(
        EcrEnvironmentUrls.hubSocketUrl(EcrEnvironment.uat),
        contains('25453'),
      );
    });
  });

  group('HttpEcrWebServiceApi.errorBody', () {
    test('unknown outcome carries nextStep', () {
      final Map<String, Object?> body = HttpEcrWebServiceApi.errorBody(
        responseCode: 'NO_RESPONSE',
        message: 'timed out',
      );
      expect(body['success'], false);
      expect(body['nextStep'], unknownOutcomeStep);
      expect(unknownOutcomeStep, 'INQUIRE_BY_MERCHANT_REFERENCE');
    });

    test('known outcome (e.g. 4xx) omits nextStep', () {
      final Map<String, Object?> body = HttpEcrWebServiceApi.errorBody(
        responseCode: '400',
        message: 'Bad Request',
        outcomeUnknown: false,
      );
      expect(body.containsKey('nextStep'), isFalse);
    });
  });

  group('WebServiceEcrClient inquiry transport failure', () {
    test('unreachable host yields EcrInquiryFailed(EcrConnectionLost)', () async {
      final WebServiceEcrClient client = WebServiceEcrClient(
        terminalSerial: 'QQW',
        config: EcrConfig(
          merchantId: '8899',
          terminalId: '999',
          environment: EcrEnvironment.sit,
          connectTimeout: const Duration(milliseconds: 1),
          responseTimeout: const Duration(milliseconds: 1),
        ),
      );
      final EcrInquiry inquiry = await client.inquireByReference(
        originalReference: 'ORD-88231ABC',
        merchantReference: 'INQ-NEW-REF01',
      );
      expect(inquiry, isA<EcrInquiryFailed>());
      expect(
        (inquiry as EcrInquiryFailed).failure,
        isA<EcrConnectionLost>(),
      );
    });
  });
}
