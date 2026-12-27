import Foundation

/// The platform-channel contract, mirroring
/// `lib/src/platform/ecr_channel_contract.dart` string for string.
///
/// The third copy of the same document — Dart, Kotlin, Swift. A channel has no
/// shared type system, so the only thing holding the three together is a test
/// on each side asserting these values against frozen literals.
enum EcrMethods {
    static let isReachable = "isReachable"
    static let probeReachability = "probeReachability"
    static let sale = "sale"
    static let void_ = "void"
    static let refund = "refund"
    static let inquire = "inquire"
    static let inquireByReference = "inquireByReference"
    static let receipt = "receipt"
    static let signOn = "signOn"
    static let closeReceipt = "closeReceipt"
    static let settlement = "settlement"
    static let printReceipt = "printReceipt"
    static let cancel = "cancel"
}

enum EcrArgs {
    static let operationId = "operationId"
    static let host = "host"
    static let serialNumber = "serialNumber"
    static let transport = "transport"
    static let config = "config"
    static let amount = "amount"
    static let receiptNumber = "receiptNumber"
    static let transactionDate = "transactionDate"
    static let originalTerminalId = "originalTerminalId"
    static let merchantReference = "merchantReference"
    static let originalMerchantReference = "originalMerchantReference"
    static let receiptImage = "receiptImage"
    /// A sale's custom fields: a list of `{label, value}` maps
    /// (`EcrCustomFieldKeys`), in print order. A list rather than a map, so the
    /// order survives the channel (`NSDictionary` would lose it). Empty when
    /// there are none.
    static let customFields = "customFields"
    /// Where the terminal shows a sale's custom fields, one setting for all of
    /// them: `EcrPrintAt` raw value, an int 1 (card screen), 2 (receipt) or 3
    /// (both), or absent / null for the terminal's default. Sale only.
    static let printAt = "printAt"
    /// Seconds the terminal keeps the result screen up, 1 to 60, or absent /
    /// null for its default. Sale, void, refund and settlement. Dart has
    /// already checked the range; the SDK checks it again.
    static let receiptTimeout = "receiptTimeout"
}

/// Keys inside each entry of `EcrArgs.customFields`.
enum EcrCustomFieldKeys {
    static let label = "label"
    static let value = "value"
}

/// Keys in the map returned by `printReceipt`.
///
/// `status` and `message` stay separate — never a combined "FAILED: …" string.
enum EcrPrintKeys {
    static let status = "status"
    static let message = "message"
    static let ok = "ok"
}

enum EcrConfigKeys {
    static let ecrId = "ecrId"
    static let currencyCode = "currencyCode"
    static let minorUnitDigits = "minorUnitDigits"
    static let port = "port"
    static let connectTimeoutMs = "connectTimeoutMs"
    static let responseTimeoutMs = "responseTimeoutMs"
    static let probeTimeoutMs = "probeTimeoutMs"
    static let secureHashKey = "secureHashKey"
    static let autoInquireOnFailure = "autoInquireOnFailure"
    static let merchantId = "merchantId"
    static let terminalId = "terminalId"
    static let environment = "environment"
}

enum EcrResultKeys {
    static let outcome = "outcome"
    static let merchantReference = "merchantReference"
    static let amount = "amount"
    static let responseCode = "responseCode"
    static let reason = "reason"
    static let rrn = "rrn"
    static let authCode = "authCode"
    static let maskedPan = "maskedPan"
    static let partialApproval = "partialApproval"
    static let requestedAmount = "requestedAmount"
    static let raw = "raw"
    static let failure = "failure"
    static let transaction = "transaction"
    static let url = "url"
    static let nextStep = "nextStep"
    static let recovered = "recovered"
    static let capabilities = "capabilities"
}

enum EcrReachabilityKeys {
    static let reachable = "reachable"
    static let host = "host"
    static let port = "port"
    static let error = "error"
    static let endpoint = "endpoint"
}

enum EcrOutcomes {
    static let approved = "approved"
    static let declined = "declined"
    static let failed = "failed"
    static let found = "found"
    static let notFound = "notFound"
    static let ready = "ready"
    static let unavailable = "unavailable"
    static let available = "available"
    /// Close-receipt: the terminal was already idle / put the receipt away.
    static let idle = "idle"
    /// Settlement. A batch left open reuses [declined].
    static let settled = "settled"
    static let nothingToSettle = "nothingToSettle"
}

enum EcrSettlementKeys {
    static let batchId = "batchId"
    static let currency = "currency"
    static let startTime = "startTime"
    static let endTime = "endTime"
    static let totalTransactions = "totalTransactions"
    static let netAmount = "netAmount"
    static let totals = "totals"
    static let count = "count"
    static let amount = "amount"
    static let status = "status"
    static let uploadedTransactions = "uploadedTransactions"
    static let message = "message"
}

enum EcrFailureKeys {
    static let kind = "kind"
    static let message = "message"
}

enum EcrFailureKinds {
    static let unreachable = "unreachable"
    static let timeout = "timeout"
    static let malformed = "malformed"
    static let connectionLost = "connectionLost"
    static let unauthenticated = "unauthenticated"
    static let cancelled = "cancelled"
    static let unsupported = "unsupported"
}

/// Values of `EcrResultKeys.nextStep`.
///
/// The protocol's own spelling, which is also the SDK's enum name — one word for
/// one meaning across the terminal, both native SDKs and the channel.
enum EcrNextSteps {
    static let none = "NONE"
    static let inquireByMerchantReference = "INQUIRE_BY_MERCHANT_REFERENCE"
}

enum EcrTransactionKeys {
    static let transactionId = "transactionId"
    static let stan = "stan"
    static let type = "type"
    static let status = "status"
    static let amount = "amount"
    static let totalAmount = "totalAmount"
    static let currency = "currency"
    static let transactionTime = "transactionTime"
    static let maskedPan = "maskedPan"
    static let cardHolderName = "cardHolderName"
    static let rrn = "rrn"
    static let authCode = "authCode"
    static let batchId = "batchId"
    static let terminalId = "terminalId"
    static let isRefunded = "isRefunded"
    static let canVoid = "canVoid"
    static let canRefund = "canRefund"
    static let partialApproval = "partialApproval"
    static let authorizedAmount = "authorizedAmount"
}

enum EcrErrorCodes {
    static let invalidArgument = "ecr_invalid_argument"
    static let internalError = "ecr_internal"
}

let kEcrMethodChannel = "com.amwalpay.ecr/methods"

enum EcrTransports {
    static let usbCable = "usb_cable"
    static let wifi = "wifi"
    static let bluetooth = "bluetooth"
    static let webService = "webService"
    /// Snake_case alias; maps to [webService].
    static let webServiceSnake = "web_service"

    /// The Amwal payment app on the same device. Android only.
    ///
    /// Named here although nothing on iOS can drive it, because the three
    /// contracts are asserted to match character for character — a constant
    /// missing on one side makes that claim false, and the next rename would
    /// go unnoticed here.
    static let paymentApp = "app_to_app"

    static func isUsbCable(_ name: String?) -> Bool {
        name == usbCable
    }

    static func isPaymentApp(_ name: String?) -> Bool {
        name == paymentApp
    }

    static func isWebService(_ name: String?) -> Bool {
        name == webService || name == webServiceSnake
    }

    /// Whether the terminal opens a socket for this transport. Wi‑Fi only.
    static func isIpTransport(_ name: String?) -> Bool {
        name == wifi
    }

    /// Whether this transport is handled by the SDK bridge on iOS.
    ///
    /// USB cable is Android-only; listing it here would reach the terminal
    /// factory, but the typed unsupported answer is produced by the call
    /// handler when [isSupportedTransport] is false.
    static func isSupportedTransport(_ name: String?) -> Bool {
        isIpTransport(name) || isWebService(name)
    }

    /// Whether an e-receipt can be fetched over this transport.
    static func supportsReceipt(_ name: String?) -> Bool {
        isIpTransport(name) || isUsbCable(name) || isPaymentApp(name)
    }

    /// Whether sign-on is useful over this transport (Wi‑Fi / USB cable).
    static func supportsSignOn(_ name: String?) -> Bool {
        isIpTransport(name) || isUsbCable(name)
    }

    /// Wi‑Fi and USB send `CLOSE_RECEIPT`. Web Service posts `/Ecr/closeReceipt`.
    /// App to app is excluded: the receipt is already closed when the answer
    /// comes back. USB cable is not driven on iOS.
    static func supportsCloseReceipt(_ name: String?) -> Bool {
        isIpTransport(name) || isUsbCable(name) || isWebService(name)
    }

    /// Wi‑Fi sends `SETTLEMENT`. Web Service posts `/Ecr/settle`. USB cable
    /// and app to app are not driven on iOS.
    static func supportsSettlement(_ name: String?) -> Bool {
        isIpTransport(name) || isWebService(name)
    }

    /// Whether a reachability probe exists without sending a transaction.
    static func hasReachabilityProbe(_ name: String?) -> Bool {
        isIpTransport(name) || isUsbCable(name) || isPaymentApp(name)
    }
}
