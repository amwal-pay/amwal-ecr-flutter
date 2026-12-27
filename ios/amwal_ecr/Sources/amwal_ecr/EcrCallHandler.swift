import Foundation
import AmwalECR

/// Where a channel call becomes an ECR operation.
///
/// The mirror of `EcrCallHandler.kt`, holding the same two guarantees:
///
/// 1. **One call, one reply.** Every path ends in exactly one [EcrReply] call,
///    and [OneShotReply] makes a second one a no-op — a terminal answering
///    after the operator has cancelled is late, not fatal.
/// 2. **Nothing is ever sent twice.** No retry, at any level, for any failure.
///
/// Free of Flutter types on purpose: [EcrReply] is all the plugin adapts, so
/// this logic is exercised by plain unit tests.
final class EcrCallHandler {

    private let terminals: EcrTerminalFactory

    /// Blocking socket work. Concurrent because a till may hold a sale open at
    /// the terminal and still want an inquiry answered beside it — which is
    /// precisely the case the protocol keeps inquiries non-blocking for.
    private let queue = DispatchQueue(
        label: "com.amwalpay.ecr.operations",
        qos: .userInitiated,
        attributes: .concurrent
    )

    private var running: [String: Operation] = [:]
    private let lock = NSLock()

    /// How many operations are in flight. For tests.
    var inFlightCount: Int {
        lock.lock(); defer { lock.unlock() }
        return running.count
    }

    init(terminals: @escaping EcrTerminalFactory = makeNativeTerminal) {
        self.terminals = terminals
    }

    /// One in-flight call: what to cancel, and who to answer.
    private final class Operation {
        let terminal: EcrTerminalPort
        let reply: OneShotReply

        init(terminal: EcrTerminalPort, reply: OneShotReply) {
            self.terminal = terminal
            self.reply = reply
        }
    }

    func handle(method: String, arguments: [String: Any]?, reply: EcrReply) {
        let once = OneShotReply(reply)

        do {
            switch method {
            case EcrMethods.cancel:
                once.success(cancel(try requireString(arguments, EcrArgs.operationId)))
            case EcrMethods.isReachable:
                try reachable(Call(arguments), once)
            case EcrMethods.probeReachability:
                try probe(Call(arguments), once)
            case EcrMethods.sale:
                try sale(Call(arguments), once)
            case EcrMethods.void_:
                try voidTransaction(Call(arguments), once)
            case EcrMethods.refund:
                try refund(Call(arguments), once)
            case EcrMethods.inquire:
                try inquire(Call(arguments), once)
            case EcrMethods.inquireByReference:
                try inquireByReference(Call(arguments), once)
            case EcrMethods.receipt:
                try receipt(Call(arguments), once)
            case EcrMethods.signOn:
                try signOn(Call(arguments), once)
            case EcrMethods.closeReceipt:
                try closeReceipt(Call(arguments), once)
            case EcrMethods.settlement:
                try settlement(Call(arguments), once)
            case EcrMethods.printReceipt:
                printReceipt(once)
            default:
                once.notImplemented()
            }
        } catch let error as EcrInvalidArgument {
            once.error(code: EcrErrorCodes.invalidArgument, message: error.message)
        } catch {
            once.error(code: EcrErrorCodes.internalError, message: error.localizedDescription)
        }
    }

    /// Abandons the wait for [operationId].
    ///
    /// Answers whether anything was still running. **This does not stop the
    /// terminal.** Nothing on the wire says "never mind": a cardholder halfway
    /// through a PIN carries on, and the payment may well complete. What is
    /// cancelled is this side's waiting.
    ///
    /// The caller is answered here and now, with `cancelled`, rather than left
    /// waiting for the socket to unwind — the same instant answer the Android
    /// host gives. The terminal's real reply, when it comes, is dropped by
    /// [OneShotReply].
    private func cancel(_ operationId: String) -> Bool {
        lock.lock()
        let operation = running.removeValue(forKey: operationId)
        lock.unlock()

        guard let operation = operation else { return false }

        // Answer first, then let go of the terminal. Cancelling the terminal
        // unwinds the waiting call on its own thread, which would otherwise
        // race this answer, win it with whatever that call returns, and leave
        // the caller without the "inquire before retrying" it needs.
        operation.reply.success(
            EcrMapping.failedResult(
                kind: EcrFailureKinds.cancelled,
                message: "The caller cancelled while the terminal had the request. "
                    + "The transaction may still have completed — inquire before retrying."
            )
        )
        operation.terminal.cancel()
        return true
    }

    private func reachable(_ call: Call, _ reply: EcrReply) throws {
        // Not registered as cancellable: a probe is bounded by probeTimeout,
        // which is three seconds, and a cancel inside that window has nothing
        // useful to do.
        guard call.isIpTransport else {
            reply.success(false)
            return
        }
        let terminal = call.terminal(terminals)
        queue.async { reply.success(terminal.isReachable()) }
    }

    private func probe(_ call: Call, _ reply: EcrReply) throws {
        guard call.isIpTransport else {
            reply.success(
                EcrMapping.reachability(
                    EcrReachability(
                        reachable: false,
                        host: call.host,
                        port: 0,
                        endpoint: call.host.isEmpty ? call.transport : call.host
                    )
                )
            )
            return
        }
        let terminal = call.terminal(terminals)
        queue.async { reply.success(EcrMapping.reachability(terminal.probeReachability())) }
    }

    private func sale(_ call: Call, _ reply: OneShotReply) throws {
        let amount = try call.requiredAmount()
        let customFields = try call.customFields()
        let printAt = try call.printAt()
        let receiptTimeout = try call.receiptTimeout()
        try run(call, reply, EcrMapping.result) {
            try $0.sale(
                amount: amount,
                merchantReference: call.merchantReference,
                customFields: customFields,
                printAt: printAt,
                receiptTimeout: receiptTimeout
            )
        }
    }

    private func voidTransaction(_ call: Call, _ reply: OneShotReply) throws {
        let receiptNumber = try call.requiredReceiptNumber("A void")
        let receiptTimeout = try call.receiptTimeout()
        try run(call, reply, EcrMapping.result) {
            try $0.void(
                receiptNumber: receiptNumber,
                originalTerminalId: call.originalTerminalId,
                merchantReference: call.merchantReference,
                receiptTimeout: receiptTimeout
            )
        }
    }

    private func refund(_ call: Call, _ reply: OneShotReply) throws {
        let amount = try call.requiredAmount()
        let receiptNumber = try call.requiredReceiptNumber("A refund")
        let receiptTimeout = try call.receiptTimeout()
        try run(call, reply, EcrMapping.result) {
            try $0.refund(
                amount: amount,
                receiptNumber: receiptNumber,
                transactionDate: call.transactionDate,
                originalTerminalId: call.originalTerminalId,
                merchantReference: call.merchantReference,
                receiptTimeout: receiptTimeout
            )
        }
    }

    private func inquire(_ call: Call, _ reply: OneShotReply) throws {
        let receiptNumber = try call.requiredReceiptNumber("An inquiry")
        try run(call, reply, EcrMapping.inquiry) {
            try $0.inquire(
                receiptNumber: receiptNumber,
                transactionDate: call.transactionDate,
                originalTerminalId: call.originalTerminalId,
                merchantReference: call.merchantReference
            )
        }
    }

    private func inquireByReference(_ call: Call, _ reply: OneShotReply) throws {
        let originalReference = try call.requiredOriginalReference()
        try run(call, reply, EcrMapping.inquiry) {
            try $0.inquireByReference(
                originalReference,
                transactionDate: call.transactionDate,
                originalTerminalId: call.originalTerminalId,
                merchantReference: call.merchantReference
            )
        }
    }

    private func receipt(_ call: Call, _ reply: OneShotReply) throws {
        let receiptNumber = try call.requiredReceiptNumber("A receipt")
        try run(call, reply, EcrMapping.receipt) {
            try $0.receipt(
                receiptNumber: receiptNumber,
                transactionDate: call.transactionDate,
                originalTerminalId: call.originalTerminalId,
                merchantReference: call.merchantReference
            )
        }
    }

    private func signOn(_ call: Call, _ reply: OneShotReply) throws {
        // Match Android: app to app / Web Service are refused before a handover.
        guard call.supportsSignOn else {
            reply.success(
                EcrMapping.failedResult(
                    kind: EcrFailureKinds.unsupported,
                    message: "Sign-on is not supported over this transport"
                )
            )
            return
        }
        try run(call, reply, EcrMapping.signOn) {
            try $0.signOn(merchantReference: call.merchantReference)
        }
    }

    private func closeReceipt(_ call: Call, _ reply: OneShotReply) throws {
        // Wi‑Fi and USB send CLOSE_RECEIPT. Web Service posts /Ecr/closeReceipt.
        // App to app already closed the receipt when the answer arrived.
        guard call.supportsCloseReceipt else {
            reply.success(
                EcrMapping.failedResult(
                    kind: EcrFailureKinds.unsupported,
                    message: "Closing the receipt is not supported over this transport"
                )
            )
            return
        }
        try run(call, reply, EcrMapping.receiptClosed) {
            try $0.closeReceipt(
                merchantReference: call.merchantReference,
                originalMerchantReference: call.originalMerchantReference
            )
        }
    }

    private func settlement(_ call: Call, _ reply: OneShotReply) throws {
        // Wi‑Fi sends SETTLEMENT. Web Service posts /Ecr/settle. USB cable and
        // app to app are not driven on iOS.
        guard call.supportsSettlement else {
            reply.success(
                EcrMapping.failedResult(
                    kind: EcrFailureKinds.unsupported,
                    message: "Settlement is not supported over this transport"
                )
            )
            return
        }
        let receiptTimeout = try call.receiptTimeout()
        try run(call, reply, EcrMapping.settlement) {
            try $0.settlement(merchantReference: call.merchantReference, receiptTimeout: receiptTimeout)
        }
    }

    /// PRINT is Android app-to-app only. iOS always answers failed unsupported.
    private func printReceipt(_ reply: OneShotReply) {
        reply.success([
            EcrPrintKeys.status: "FAILED",
            EcrPrintKeys.message:
                "Print is only available over app to app on Android. Nothing was sent.",
            EcrPrintKeys.ok: false,
        ])
    }

    /// Runs one operation, registers it so it can be cancelled, and replies
    /// exactly once with [encode]'s map.
    private func run<T>(
        _ call: Call,
        _ reply: OneShotReply,
        _ encode: @escaping (T) -> [String: Any],
        _ block: @escaping (EcrTerminalPort) throws -> T
    ) throws {
        guard call.isSupportedTransport else {
            reply.success(
                EcrMapping.failedResult(
                    kind: EcrFailureKinds.unsupported,
                    message: unsupportedTransportMessage(call.transport)
                )
            )
            return
        }

        let terminal = call.terminal(terminals)
        let operationId = call.operationId

        lock.lock()
        running[operationId] = Operation(terminal: terminal, reply: reply)
        lock.unlock()

        queue.async { [weak self] in
            defer { self?.deregister(operationId) }
            do {
                reply.success(encode(try block(terminal)))
            } catch let error as EcrInvalidArgument {
                reply.error(code: EcrErrorCodes.invalidArgument, message: error.message)
            } catch {
                reply.error(code: EcrErrorCodes.internalError, message: error.localizedDescription)
            }
        }
    }

    private func deregister(_ operationId: String) {
        lock.lock()
        running.removeValue(forKey: operationId)
        lock.unlock()
    }

    /// One call's arguments, read once and checked as they are read.
    private struct Call {
        let operationId: String
        let host: String
        let serialNumber: String
        let transport: String
        let transactionDate: String
        let originalTerminalId: String
        let merchantReference: String
        let originalMerchantReference: String

        private let raw: [String: Any]
        private let config: EcrConfig

        init(_ arguments: [String: Any]?) throws {
            guard let arguments = arguments else {
                throw EcrInvalidArgument("The call carried no arguments")
            }
            raw = arguments
            operationId = try requireString(arguments, EcrArgs.operationId)
            transport = arguments[EcrArgs.transport] as? String ?? EcrTransports.wifi
            host = (EcrTransports.isWebService(transport) || EcrTransports.isUsbCable(transport))
                ? (arguments[EcrArgs.host] as? String ?? "")
                : try requireString(arguments, EcrArgs.host)
            serialNumber = arguments[EcrArgs.serialNumber] as? String ?? ""
            transactionDate = arguments[EcrArgs.transactionDate] as? String ?? ""
            originalTerminalId = arguments[EcrArgs.originalTerminalId] as? String ?? ""
            merchantReference = arguments[EcrArgs.merchantReference] as? String ?? ""
            originalMerchantReference =
                (arguments[EcrArgs.originalMerchantReference] as? String)?.trimmed ?? ""
            config = EcrMapping.config(arguments[EcrArgs.config] as? [String: Any])
        }

        var isIpTransport: Bool { EcrTransports.isIpTransport(transport) }

        var isSupportedTransport: Bool { EcrTransports.isSupportedTransport(transport) }

        var supportsSignOn: Bool { EcrTransports.supportsSignOn(transport) }

        var supportsCloseReceipt: Bool { EcrTransports.supportsCloseReceipt(transport) }

        var supportsSettlement: Bool { EcrTransports.supportsSettlement(transport) }

        func terminal(_ factory: EcrTerminalFactory) -> EcrTerminalPort {
            factory(host, serialNumber, transport, config)
        }

        func requiredAmount() throws -> Decimal {
            guard let amount = try EcrMapping.amount(raw[EcrArgs.amount]) else {
                throw EcrInvalidArgument("This operation needs an amount")
            }
            return amount
        }

        func requiredReceiptNumber(_ operation: String) throws -> String {
            let value = (raw[EcrArgs.receiptNumber] as? String)?.trimmed ?? ""
            guard !value.isEmpty else {
                throw EcrInvalidArgument("\(operation) needs the original's receipt number")
            }
            return value
        }

        /// A sale's custom fields, in the order Dart sent them. Absent or empty
        /// is none. Dart has already checked the rules (count, lengths,
        /// characters); the SDK's `sale` checks them again,
        /// exactly as it does the merchant reference.
        func customFields() throws -> [EcrCustomField] {
            guard let value = raw[EcrArgs.customFields], !(value is NSNull) else {
                return []
            }
            guard let entries = value as? [Any] else {
                throw EcrInvalidArgument("\"\(EcrArgs.customFields)\" must be a list")
            }
            return try entries.enumerated().map { index, entry in
                guard let field = entry as? [String: Any] else {
                    throw EcrInvalidArgument("customFields[\(index)] is not a map")
                }
                guard let label = field[EcrCustomFieldKeys.label] as? String else {
                    throw EcrInvalidArgument("customFields[\(index)].label is required")
                }
                return EcrCustomField(
                    label: label,
                    value: field[EcrCustomFieldKeys.value] as? String ?? ""
                )
            }
        }

        /// Seconds the terminal keeps the result screen up, or nil for its
        /// default. Dart sends an `int`; anything else is a broken call,
        /// refused here rather than sent.
        /// Where the terminal shows a sale's custom fields: nil for its default
        /// (card screen), otherwise the `EcrPrintAt` for 1, 2 or 3. Anything
        /// else is a broken call, refused rather than sent.
        func printAt() throws -> EcrPrintAt? {
            guard let value = raw[EcrArgs.printAt], !(value is NSNull) else {
                return nil
            }
            guard let number = value as? NSNumber,
                  CFNumberIsFloatType(number) == false,
                  let wire = Int(exactly: number.int64Value),
                  let printAt = EcrPrintAt(rawValue: wire)
            else {
                throw EcrInvalidArgument("\"\(EcrArgs.printAt)\" must be 1, 2 or 3")
            }
            return printAt
        }

        func receiptTimeout() throws -> Int? {
            guard let value = raw[EcrArgs.receiptTimeout], !(value is NSNull) else {
                return nil
            }
            // A Dart int arrives as NSNumber; a Dart double would too, so the
            // value must come back unchanged as a whole number.
            guard let number = value as? NSNumber,
                  CFNumberIsFloatType(number) == false,
                  let seconds = Int(exactly: number.int64Value)
            else {
                throw EcrInvalidArgument("\"\(EcrArgs.receiptTimeout)\" must be a whole number")
            }
            return seconds
        }

        func requiredOriginalReference() throws -> String {
            let value = (raw[EcrArgs.originalMerchantReference] as? String)?.trimmed ?? ""
            guard !value.isEmpty else {
                throw EcrInvalidArgument("An inquiry by reference needs the original's reference")
            }
            return value
        }
    }
}

private func requireString(_ arguments: [String: Any]?, _ key: String) throws -> String {
    guard let value = arguments?[key] as? String, !value.isEmpty else {
        throw EcrInvalidArgument("\"\(key)\" is required and was missing")
    }
    return value
}

/// Where a call's answer goes.
///
/// `FlutterResult` in production; a recorder in tests.
protocol EcrReply: AnyObject {
    func success(_ value: Any?)
    func error(code: String, message: String?)
    func notImplemented()
}

/// Lets the first answer through and drops the rest.
///
/// The late-callback guard. Answering a Flutter method call twice is undefined
/// on the engine side, and the one time it happens is the one time it must not:
/// a terminal replying after the operator has already cancelled and moved on.
final class OneShotReply: EcrReply {

    private let delegate: EcrReply
    private let lock = NSLock()
    private var answered = false

    init(_ delegate: EcrReply) { self.delegate = delegate }

    /// Whether the answer has been delivered. For tests.
    var hasAnswered: Bool {
        lock.lock(); defer { lock.unlock() }
        return answered
    }

    private func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if answered { return false }
        answered = true
        return true
    }

    func success(_ value: Any?) {
        if claim() { delegate.success(value) }
    }

    func error(code: String, message: String?) {
        if claim() { delegate.error(code: code, message: message) }
    }

    func notImplemented() {
        if claim() { delegate.notImplemented() }
    }
}
