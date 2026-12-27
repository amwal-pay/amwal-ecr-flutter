package com.amwalpay.ecr.flutter

import com.amwalpay.ecr.EcrCustomField
import com.amwalpay.ecr.EcrInquiry
import com.amwalpay.ecr.EcrPrintAt
import com.amwalpay.ecr.EcrReachability
import com.amwalpay.ecr.EcrReceipt
import com.amwalpay.ecr.EcrReceiptClosed
import com.amwalpay.ecr.EcrSettlement
import com.amwalpay.ecr.EcrResult
import com.amwalpay.ecr.EcrSignOn
import java.math.BigDecimal

/**
 * The part of the ECR SDK this wrapper uses.
 *
 * `EcrTerminal` and `EcrWebServiceTerminal` are final classes, so a seam is
 * needed to test the handler without a terminal on the network.
 */
internal interface EcrTerminalPort {

    suspend fun isReachable(): Boolean

    suspend fun probeReachability(): EcrReachability

    /**
     * [customFields] are shown in order, where [printAt] says (null: the
     * terminal's default, the card screen). An app-to-app port drops both: the
     * payment app ignores `customField`.
     */
    suspend fun sale(
        amount: BigDecimal,
        merchantReference: String,
        customFields: List<EcrCustomField> = emptyList(),
        printAt: EcrPrintAt? = null,
        receiptTimeout: Int? = null,
    ): EcrResult

    suspend fun void(
        receiptNumber: String,
        originalTerminalId: String,
        merchantReference: String,
        receiptTimeout: Int? = null,
    ): EcrResult

    suspend fun refund(
        amount: BigDecimal,
        receiptNumber: String,
        transactionDate: String,
        originalTerminalId: String,
        merchantReference: String,
        receiptTimeout: Int? = null,
    ): EcrResult

    suspend fun inquire(
        receiptNumber: String,
        transactionDate: String,
        originalTerminalId: String,
        merchantReference: String,
    ): EcrInquiry

    suspend fun inquireByReference(
        originalReference: String,
        transactionDate: String,
        originalTerminalId: String,
        merchantReference: String,
    ): EcrInquiry

    suspend fun receipt(
        receiptNumber: String,
        transactionDate: String,
        originalTerminalId: String,
        merchantReference: String,
    ): EcrReceipt

    /** Asks what the terminal is and what it will accept. */
    suspend fun signOn(merchantReference: String): EcrSignOn

    /** Asks the terminal to put its receipt away and go back to idle. */
    suspend fun closeReceipt(
        merchantReference: String,
        originalMerchantReference: String = "",
    ): EcrReceiptClosed

    /** Asks the terminal to settle its current batch. */
    suspend fun settlement(merchantReference: String, receiptTimeout: Int? = null): EcrSettlement
}

/** Builds the port for one call's terminal. Replaced in tests. */
internal fun interface EcrTerminalFactory {
    fun create(
        host: String,
        serialNumber: String,
        transport: String,
        config: com.amwalpay.ecr.EcrConfig,
    ): EcrTerminalPort
}
