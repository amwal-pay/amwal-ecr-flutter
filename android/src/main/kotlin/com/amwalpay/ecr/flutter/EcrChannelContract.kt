package com.amwalpay.ecr.flutter

/**
 * The platform-channel contract, mirroring
 * `lib/src/platform/ecr_channel_contract.dart` string for string.
 *
 * The two files are the same document written twice, which is the price of a
 * channel: there is no shared type system across it. `EcrChannelContractTest`
 * asserts these values against frozen literals, and the Dart contract test
 * asserts its own against the same ones, so a rename that lands on one side
 * only fails a test rather than silently going unanswered at a till.
 */
internal object EcrMethods {
    const val IS_REACHABLE = "isReachable"
    const val PROBE_REACHABILITY = "probeReachability"
    const val SALE = "sale"
    const val VOID = "void"
    const val REFUND = "refund"
    const val INQUIRE = "inquire"
    const val INQUIRE_BY_REFERENCE = "inquireByReference"
    const val RECEIPT = "receipt"
    const val SIGN_ON = "signOn"
    const val CLOSE_RECEIPT = "closeReceipt"
    const val SETTLEMENT = "settlement"
    const val PRINT_RECEIPT = "printReceipt"
    const val CANCEL = "cancel"
}

internal object EcrArgs {
    const val OPERATION_ID = "operationId"
    const val HOST = "host"
    const val SERIAL_NUMBER = "serialNumber"
    const val TRANSPORT = "transport"
    const val CONFIG = "config"
    const val AMOUNT = "amount"
    const val RECEIPT_NUMBER = "receiptNumber"
    const val TRANSACTION_DATE = "transactionDate"
    const val ORIGINAL_TERMINAL_ID = "originalTerminalId"
    const val MERCHANT_REFERENCE = "merchantReference"
    const val ORIGINAL_MERCHANT_REFERENCE = "originalMerchantReference"
    const val RECEIPT_IMAGE = "receiptImage"

    /**
     * A sale's custom fields: a list of `{label, value}` maps
     * ([EcrCustomFieldKeys]), in print order. A list rather than a map, so the
     * order survives the channel. Empty when there are none.
     */
    const val CUSTOM_FIELDS = "customFields"

    /**
     * Where the terminal shows a sale's custom fields, one setting for all of
     * them: `EcrPrintAt.wire`, an int 1 (card screen), 2 (receipt) or 3 (both),
     * or absent / null for the terminal's default (card screen). Sale only.
     */
    const val PRINT_AT = "printAt"

    /**
     * Seconds the terminal keeps the result screen up, 1 to 60, or absent / null
     * for the terminal's default. Sale, void, refund and settlement. Dart has
     * already checked the range; the SDK checks it again.
     */
    const val RECEIPT_TIMEOUT = "receiptTimeout"
}

/** Keys inside each entry of [EcrArgs.CUSTOM_FIELDS]. */
internal object EcrCustomFieldKeys {
    const val LABEL = "label"
    const val VALUE = "value"
}

/**
 * Keys in the map returned by [EcrMethods.PRINT_RECEIPT].
 *
 * [STATUS] and [MESSAGE] stay separate — never a combined "FAILED: …" string.
 */
internal object EcrPrintKeys {
    const val STATUS = "status"
    const val MESSAGE = "message"
    const val OK = "ok"
}

internal object EcrConfigKeys {
    const val ECR_ID = "ecrId"
    const val CURRENCY_CODE = "currencyCode"
    const val MINOR_UNIT_DIGITS = "minorUnitDigits"
    const val PORT = "port"
    const val CONNECT_TIMEOUT_MS = "connectTimeoutMs"
    const val RESPONSE_TIMEOUT_MS = "responseTimeoutMs"
    const val PROBE_TIMEOUT_MS = "probeTimeoutMs"
    const val SECURE_HASH_KEY = "secureHashKey"
    const val AUTO_INQUIRE_ON_FAILURE = "autoInquireOnFailure"
    const val MERCHANT_ID = "merchantId"
    const val TERMINAL_ID = "terminalId"
    const val ENVIRONMENT = "environment"
}

internal object EcrResultKeys {
    const val OUTCOME = "outcome"
    const val MERCHANT_REFERENCE = "merchantReference"
    const val AMOUNT = "amount"
    const val RESPONSE_CODE = "responseCode"
    const val REASON = "reason"
    const val RRN = "rrn"
    const val AUTH_CODE = "authCode"
    const val MASKED_PAN = "maskedPan"
    const val PARTIAL_APPROVAL = "partialApproval"
    const val REQUESTED_AMOUNT = "requestedAmount"
    const val RAW = "raw"
    const val CAPABILITIES = "capabilities"
    const val FAILURE = "failure"
    const val TRANSACTION = "transaction"
    const val URL = "url"
    const val NEXT_STEP = "nextStep"
    const val RECOVERED = "recovered"
}

internal object EcrReachabilityKeys {
    const val REACHABLE = "reachable"
    const val HOST = "host"
    const val PORT = "port"
    const val ERROR = "error"
    const val ENDPOINT = "endpoint"
}

internal object EcrOutcomes {
    const val APPROVED = "approved"
    const val DECLINED = "declined"
    const val FAILED = "failed"
    const val FOUND = "found"
    const val NOT_FOUND = "notFound"
    const val READY = "ready"
    const val UNAVAILABLE = "unavailable"

    /** Close-receipt outcome. A refusal reuses [DECLINED]. */
    const val IDLE = "idle"

    /** Sign-on outcome. A terminal that cannot serve reuses [UNAVAILABLE]. */
    const val AVAILABLE = "available"

    /** Settlement outcomes. A batch left open reuses [DECLINED]. */
    const val SETTLED = "settled"
    const val NOTHING_TO_SETTLE = "nothingToSettle"
}

internal object EcrFailureKeys {
    const val KIND = "kind"
    const val MESSAGE = "message"
}

internal object EcrFailureKinds {
    const val UNREACHABLE = "unreachable"
    const val TIMEOUT = "timeout"
    const val MALFORMED = "malformed"
    const val CONNECTION_LOST = "connectionLost"
    const val UNAUTHENTICATED = "unauthenticated"
    const val CANCELLED = "cancelled"
    const val UNSUPPORTED = "unsupported"
}

/**
 * Values of [EcrResultKeys.NEXT_STEP].
 *
 * The protocol's own spelling, which is also the SDK's enum name — one word for
 * one meaning across the terminal, both native SDKs and the channel.
 */
internal object EcrNextSteps {
    const val NONE = "NONE"
    const val INQUIRE_BY_MERCHANT_REFERENCE = "INQUIRE_BY_MERCHANT_REFERENCE"
}

internal object EcrTransactionKeys {
    const val TRANSACTION_ID = "transactionId"
    const val STAN = "stan"
    const val TYPE = "type"
    const val STATUS = "status"
    const val AMOUNT = "amount"
    const val TOTAL_AMOUNT = "totalAmount"
    const val CURRENCY = "currency"
    const val TRANSACTION_TIME = "transactionTime"
    const val MASKED_PAN = "maskedPan"
    const val CARD_HOLDER_NAME = "cardHolderName"
    const val RRN = "rrn"
    const val AUTH_CODE = "authCode"
    const val BATCH_ID = "batchId"
    const val TERMINAL_ID = "terminalId"
    const val IS_REFUNDED = "isRefunded"
    const val CAN_VOID = "canVoid"
    const val CAN_REFUND = "canRefund"
    const val PARTIAL_APPROVAL = "partialApproval"
    const val AUTHORIZED_AMOUNT = "authorizedAmount"
}

internal object EcrErrorCodes {
    const val INVALID_ARGUMENT = "ecr_invalid_argument"
    const val INTERNAL = "ecr_internal"
}

internal const val ECR_METHOD_CHANNEL = "com.amwalpay.ecr/methods"

/** Transport names as the Dart side spells them. */
internal object EcrTransports {
    const val USB_CABLE = "usb_cable"
    const val WIFI = "wifi"
    const val BLUETOOTH = "bluetooth"
    const val WEB_SERVICE = "webService"
    /** Snake_case alias; maps to [WEB_SERVICE]. */
    const val WEB_SERVICE_SNAKE = "web_service"

    /** The Amwal payment app on this same device. */
    const val PAYMENT_APP = "app_to_app"

    fun isUsbCable(name: String?): Boolean = name == USB_CABLE

    fun isPaymentApp(name: String?): Boolean = name == PAYMENT_APP

    fun isWebService(name: String?): Boolean =
        name == WEB_SERVICE || name == WEB_SERVICE_SNAKE

    /** Whether the terminal opens a socket for this transport. Wi‑Fi only. */
    fun isIpTransport(name: String?): Boolean = name == WIFI

    /**
     * Whether receipt fetch is available.
     *
     * Everything but Web Service. The payment app on this device keeps the
     * same record and answers the same request, and the Kotlin SDK allows it.
     */
    fun supportsReceipt(name: String?): Boolean =
        name == WIFI || isUsbCable(name) || isPaymentApp(name)

    /**
     * Whether the terminal can be asked what it is over this transport.
     *
     * Narrower than [supportsReceipt]: the payment app is excluded. A sign-on
     * there costs a visible handover — this app to the background, the payment
     * app to the front — to learn what the next refusal carries anyway.
     */
    fun supportsSignOn(name: String?): Boolean =
        isIpTransport(name) || isUsbCable(name)

    /**
     * Whether the terminal can usefully be asked to put its receipt away.
     *
     * App to app is excluded, and not because it would fail — because it has
     * already happened. An app-to-app answer is held until the operator closes
     * the receipt, so by the time the till has a result the terminal is idle
     * again. Sending it anyway brings the payment app forward for a moment and
     * sends it away again, for nothing. Web Service posts `/Ecr/closeReceipt`.
     */
    fun supportsCloseReceipt(name: String?): Boolean =
        isIpTransport(name) || isUsbCable(name) || isWebService(name)

    /**
     * Whether the terminal can be asked to settle its batch: Wi‑Fi, USB cable,
     * app to app, and Web Service (`/Ecr/settle`).
     */
    fun supportsSettlement(name: String?): Boolean =
        isIpTransport(name) || isUsbCable(name) || isPaymentApp(name) ||
            isWebService(name)

    /**
     * Whether the terminal can be asked if it is there without sending a
     * transaction.
     *
     * Named rather than written as "not web service" at each call site: it was
     * the same answer as [supportsReceipt] for three transports and is not for
     * the fourth. The payment app can be checked — is it installed, will it
     * accept a request — and cannot hand over a receipt.
     */
    fun hasReachabilityProbe(name: String?): Boolean =
        isIpTransport(name) || isUsbCable(name) || isPaymentApp(name)

    /** Whether this Flutter plugin can drive transactions over this transport. */
    fun isSupportedTransport(name: String?): Boolean =
        isIpTransport(name) || isUsbCable(name) || isWebService(name) ||
            isPaymentApp(name)
}

/**
 * Keys inside the [EcrResultKeys.CAPABILITIES] map.
 *
 * The terminal's own field names, carried across the channel unchanged, so the
 * Dart side reads the same words the wire uses.
 */
internal object EcrCapabilityKeys {
    const val AVAILABLE = "available"
    const val REASON = "reason"
    const val ECR_MODE = "ecrMode"
    const val TERMINAL_NAME = "terminalName"
    const val CURRENCY_CODE = "currencyCode"
    const val MINOR_UNIT_DIGITS = "minorUnitDigits"
    const val E_RECEIPT = "eReceipt"
    const val PHYSICAL_RECEIPT = "physicalReceipt"
    const val PERMITTED_TRANSACTIONS = "permittedTransactions"
    const val MESSAGE_TYPE = "messageType"
    const val MIN_AMOUNT = "minAmount"
    const val MAX_AMOUNT = "maxAmount"
}

/** Keys in a settlement map, beside the shared [EcrResultKeys]. */
internal object EcrSettlementKeys {
    const val BATCH_ID = "batchId"
    const val CURRENCY = "currency"
    const val START_TIME = "startTime"
    const val END_TIME = "endTime"
    const val TOTAL_TRANSACTIONS = "totalTransactions"
    const val NET_AMOUNT = "netAmount"

    /** A map of type (`SALE`, `REFUND`, …) to `{count, amount}`. */
    const val TOTALS = "totals"
    const val COUNT = "count"
    const val AMOUNT = "amount"

    /** The terminal's `settlementStatus` on a batch left open. */
    const val STATUS = "status"
    const val UPLOADED_TRANSACTIONS = "uploadedTransactions"
    const val MESSAGE = "message"
}
