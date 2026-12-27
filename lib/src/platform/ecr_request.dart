import 'dart:typed_data';

import '../model/ecr_amount.dart';
import '../model/ecr_config.dart';
import '../model/ecr_custom_field.dart';
import '../model/ecr_transport.dart';
import 'ecr_channel_contract.dart';

/// One call's worth of arguments, on their way to the host.
///
/// Every field the channel carries is here, so the arguments a host receives
/// can be asserted against this one object rather than reconstructed from six
/// call sites.
final class EcrRequest {
  /// Built by [EcrTerminal] for each call; assembled by hand only in tests.
  const EcrRequest({
    required this.operationId,
    required this.host,
    required this.serialNumber,
    required this.transport,
    required this.config,
    this.amount,
    this.receiptNumber = '',
    this.transactionDate = '',
    this.originalTerminalId = '',
    this.merchantReference = '',
    this.originalMerchantReference = '',
    this.receiptImage,
    this.customFields = const <EcrCustomField>[],
    this.printAt,
    this.receiptTimeout,
  });

  /// Client-generated handle, so a cancel can name this call.
  final String operationId;

  /// The terminal's address on the local network.
  final String host;

  /// The terminal's serial number, as the operator registered it.
  final String serialNumber;

  /// How the terminal is attached, from its TMS profile.
  final EcrTransport transport;

  /// How this till identifies itself and how long it waits.
  final EcrConfig config;

  /// Null for operations that carry no amount — a void takes the original's.
  ///
  /// Nullable on the channel too: the host reads its absence as "this
  /// operation has no amount", exactly as the wire protocol reads a missing
  /// field.
  final EcrAmount? amount;

  /// The original's receipt number as the operator typed it, unpadded.
  final String receiptNumber;

  /// The original's day as `yyyyMMdd`.
  final String transactionDate;

  /// Empty means "this terminal" — never null, matching the native defaults.
  final String originalTerminalId;

  /// The till's own reference for this request.
  ///
  /// Empty has the native SDK generate one, which comes back on the result — so
  /// a caller that does not number its own orders still gets a handle it can
  /// inquire by later.
  final String merchantReference;

  /// The reference an *earlier* transaction was sent with, for a lookup by
  /// reference. Empty for every other call.
  final String originalMerchantReference;

  /// PNG/JPEG bytes for [EcrMethods.printReceipt]. Null on every other call.
  final Uint8List? receiptImage;

  /// A sale's labelled fields, already checked and with their labels
  /// trimmed. Empty on every other call.
  final List<EcrCustomField> customFields;

  /// Where the terminal shows [customFields], one setting for all of them.
  /// Null for the terminal's default (card screen), and on every call but a
  /// sale.
  final EcrPrintAt? printAt;

  /// Seconds the terminal keeps the result screen up, already checked to be
  /// 1 to 60. Null keeps the terminal's default, and on every call that has no
  /// result screen.
  final int? receiptTimeout;

  /// The argument map as it crosses the channel.
  ///
  /// Amounts go as a decimal string in major units. The host converts to minor
  /// units with [EcrConfig.minorUnitDigits], so the conversion happens once, in
  /// the same place on both platforms, using the same rounding.
  Map<String, Object?> toArguments() => <String, Object?>{
        EcrArgs.operationId: operationId,
        EcrArgs.host: host,
        EcrArgs.serialNumber: serialNumber,
        EcrArgs.transport: transport.channelName,
        EcrArgs.config: <String, Object?>{
          EcrConfigKeys.ecrId: config.ecrId,
          EcrConfigKeys.currencyCode: config.currencyCode,
          EcrConfigKeys.minorUnitDigits: config.minorUnitDigits,
          EcrConfigKeys.port: config.port,
          EcrConfigKeys.connectTimeoutMs: config.connectTimeout.inMilliseconds,
          EcrConfigKeys.responseTimeoutMs: config.responseTimeout.inMilliseconds,
          EcrConfigKeys.probeTimeoutMs: config.probeTimeout.inMilliseconds,
          EcrConfigKeys.secureHashKey: config.secureHashKey,
          EcrConfigKeys.autoInquireOnFailure: config.autoInquireOnFailure,
          EcrConfigKeys.merchantId: config.merchantId,
          EcrConfigKeys.terminalId: config.terminalId,
          EcrConfigKeys.environment: config.environment.wireName,
        },
        EcrArgs.amount: amount?.toWireString(),
        EcrArgs.receiptNumber: receiptNumber,
        EcrArgs.transactionDate: transactionDate,
        EcrArgs.originalTerminalId: originalTerminalId,
        EcrArgs.merchantReference: merchantReference,
        EcrArgs.originalMerchantReference: originalMerchantReference,
        EcrArgs.receiptImage: receiptImage,
        // A list, in order — a map keyed by label would lose the order on a
        // HashMap or NSDictionary, and the order is what gets printed.
        EcrArgs.customFields: <Map<String, String>>[
          for (final EcrCustomField field in customFields)
            <String, String>{
              EcrCustomFieldKeys.label: field.label,
              EcrCustomFieldKeys.value: field.value,
            },
        ],
        EcrArgs.printAt: printAt?.wire,
        EcrArgs.receiptTimeout: receiptTimeout,
      };

  @override
  String toString() => 'EcrRequest(operationId: $operationId, host: $host, '
      'transport: ${transport.name})';
}
