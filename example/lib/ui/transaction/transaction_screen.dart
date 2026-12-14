import 'package:amwal_ecr/amwal_ecr.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/terminal.dart';
import '../../data/terminal_repository.dart';
import '../../print/print_outcome_dialog.dart';
import '../components/amount_field.dart';
import '../components/dropdown.dart';
import '../status/sign_on_status.dart';
import '../status/terminal_sign_on_state.dart';
import 'terminal_config_card.dart';
import 'transaction_controller.dart';
import 'transaction_form.dart';
import 'transaction_result_dialog.dart';
import 'transaction_state.dart';

/// The till. Mirrors `TransactionScreen.kt`.
class TransactionScreen extends StatefulWidget {
  const TransactionScreen({
    super.key,
    required this.repository,
    required this.onManageTerminals,
  });

  final TerminalRepository repository;
  final Future<void> Function() onManageTerminals;

  @override
  State<TransactionScreen> createState() => _TransactionScreenState();
}

class _TransactionScreenState extends State<TransactionScreen> {
  late final TransactionController _controller =
      TransactionController(widget.repository);

  TransactionFormState _form = TransactionFormState();
  List<Terminal> _terminals = const <Terminal>[];
  String? _selectedSerial;

  // Held rather than rebuilt each frame: a TextEditingController created inside
  // build() throws the caret back to the start on every keystroke, which on a
  // six-digit receipt number is the difference between usable and not.
  final TextEditingController _receiptNumber = TextEditingController();
  final TextEditingController _originalReference = TextEditingController();
  final TextEditingController _merchantReference = TextEditingController();
  final TextEditingController _receiptTimeout = TextEditingController();
  final TextEditingController _originalTerminalId = TextEditingController();
  final TextEditingController _originalDate = TextEditingController();

  /// Whether a result dialog is on screen, so it is shown once and not again on
  /// every rebuild.
  bool _showingResult = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onStateChanged);
    _reloadTerminals();
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onStateChanged)
      ..dispose();
    _receiptNumber.dispose();
    _originalReference.dispose();
    _merchantReference.dispose();
    _receiptTimeout.dispose();
    _originalTerminalId.dispose();
    _originalDate.dispose();
    super.dispose();
  }

  Future<void> _reloadTerminals() async {
    final List<Terminal> terminals = await widget.repository.observeAll().first;
    if (!mounted) return;
    setState(() => _terminals = terminals);
    final Terminal? selected = _terminal;
    if (selected != null) {
      await _controller.updateSelectedTerminal(selected);
    } else {
      await _controller.updateSelectedTerminal(null);
    }
  }

  /// Keep the selection pinned to its serial number as the list reloads.
  Terminal? get _terminal {
    for (final Terminal terminal in _terminals) {
      if (terminal.serialNumber == _selectedSerial) return terminal;
    }
    return _terminals.isEmpty ? null : _terminals.first;
  }

  void _onStateChanged() {
    // A type the terminal has stopped permitting cannot stay selected, or the
    // operator sends a request the form itself no longer offers.
    final List<EcrTransactionType> available = _controller.availableTypes;
    if (!available.contains(_form.type)) {
      _receiptNumber.clear();
      _originalReference.clear();
      _merchantReference.clear();
      _originalTerminalId.clear();
      _form = TransactionFormState(type: available.first);
    }
    setState(() {});
    _maybeShowResult();
  }

  /// Shown once: acknowledging returns the state to idle, and the amount is
  /// cleared so the next transaction starts fresh.
  Future<void> _maybeShowResult() async {
    if (_showingResult) return;

    final TransactionState state = _controller.state;
    final Widget? dialog = switch (state) {
      TransactionCompleted(:final EcrResult result, :final EcrTransactionType type) =>
        TransactionResultDialog(
          result: result,
          type: type,
          onDismiss: _dismissResult,
          onPrintReceipt: _printCallback(result, type),
          onCloseReceipt: _closeReceiptCallback(),
        ),
      final TransactionInquired inquired => InquiryResultDialog(
          state: inquired,
          operationTimer: _controller.operationTimer,
          onRequestReceipt: _controller.requestReceipt,
          onCancelFetch: inquired.fetchingReceipt
              ? _controller.cancelOperation
              : null,
          onDismiss: _dismissResult,
        ),
      TransactionSettled(:final EcrSettlement settlement) =>
        SettlementResultDialog(
          settlement: settlement,
          onDismiss: _dismissResult,
          onCloseReceipt: _closeReceiptCallback(),
        ),
      TransactionFailed(:final String message) => TransactionFailureDialog(
          reason: message,
          onDismiss: _dismissResult,
        ),
      _ => null,
    };
    if (dialog == null) return;

    _showingResult = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      // Rebuilt from the controller so the inquiry dialog can show the receipt
      // once it arrives, rather than being a snapshot of the moment it opened.
      builder: (BuildContext context) => ListenableBuilder(
        listenable: _controller,
        builder: (BuildContext context, Widget? _) {
          final TransactionState current = _controller.state;
          return switch (current) {
            TransactionCompleted(
              :final EcrResult result,
              :final EcrTransactionType type
            ) =>
              TransactionResultDialog(
                result: result,
                type: type,
                onDismiss: _dismissResult,
                onPrintReceipt: _printCallback(result, type),
                onCloseReceipt: _closeReceiptCallback(),
              ),
            final TransactionInquired inquired => InquiryResultDialog(
                state: inquired,
                operationTimer: _controller.operationTimer,
                onRequestReceipt: _controller.requestReceipt,
                onCancelFetch: inquired.fetchingReceipt
                    ? _controller.cancelOperation
                    : null,
                onDismiss: _dismissResult,
              ),
            TransactionSettled(:final EcrSettlement settlement) =>
              SettlementResultDialog(
                settlement: settlement,
                onDismiss: _dismissResult,
                onCloseReceipt: _closeReceiptCallback(),
              ),
            TransactionFailed(:final String message) =>
              TransactionFailureDialog(
                reason: message,
                onDismiss: _dismissResult,
              ),
            _ => const SizedBox.shrink(),
          };
        },
      ),
    );
    _showingResult = false;
  }

  /// App-to-app + approved only. Other transports keep the button hidden.
  VoidCallback? _printCallback(EcrResult result, EcrTransactionType type) {
    if (result is! EcrApproved) return null;
    if (_controller.selectedConfig?.usesPaymentApp != true) return null;
    return () => _printReceipt(result, type);
  }

  Future<void> _printReceipt(
    EcrApproved result,
    EcrTransactionType type,
  ) async {
    final EcrPrintOutcome? outcome =
        await _controller.printReceiptOnPaymentApp(result, type);
    if (outcome == null || !mounted) return;
    await showPrintOutcomeDialog(context, outcome);
  }

  /// Wi‑Fi, USB cable, and Web Service. App to app keeps the button hidden.
  VoidCallback? _closeReceiptCallback() =>
      _controller.canCloseTerminalReceipt ? _closeTerminalReceipt : null;

  /// Asks the terminal to put its receipt away, and says what it answered.
  ///
  /// The result dialog stays open: the cashier may still be reading it.
  Future<void> _closeTerminalReceipt() async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String message;
    try {
      final EcrReceiptClosed? closed = await _controller.closeTerminalReceipt();
      message = switch (closed) {
        null => 'No terminal selected',
        EcrReceiptClosedIdle() => 'Terminal is back on its idle screen',
        EcrReceiptClosedRefused(:final String reason) =>
          'Terminal refused: $reason',
        EcrReceiptClosedFailed(:final EcrFailure failure) =>
          'Could not reach the terminal: ${failure.message}',
      };
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Could not close the receipt: $e')),
      );
      return;
    }
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Asks the cashier before settling: the terminal starts as soon as it is
  /// asked and does not ask again.
  Future<void> _confirmSettlement() async {
    // The summary stays up as long as a receipt would: the same field. App to
    // app does not carry it, so the field is hidden and not used there.
    final String? timeoutError = _appToApp
        ? null
        : TransactionFormState.receiptTimeoutErrorOf(_receiptTimeout.text);
    if (timeoutError != null) {
      setState(() => _form = _form.copyWith(
            errors: FormErrors(receiptTimeout: timeoutError),
          ));
      return;
    }
    final String name = _terminal?.name ?? 'the terminal';
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Manual settlement'),
        content: Text(
          'Settle $name now? It closes the current batch and prints the '
          'settlement receipt.',
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('manualSettlementCancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('manualSettlementConfirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Settle'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _controller.startSettlement(
        receiptTimeout: _appToApp
            ? null
            : TransactionFormState.receiptTimeoutSeconds(_receiptTimeout.text),
      );
    }
  }

  /// App to app carries no result-screen time: the payment app keeps its 15 s.
  bool get _appToApp => _controller.selectedConfig?.usesPaymentApp == true;

  void _dismissResult() {
    Navigator.of(context).pop();
    _controller.resultAcknowledged();
    _merchantReference.clear();
    _originalReference.clear();
    setState(() => _form = _form.copyWith(
          amountDigits: '',
          merchantReference: '',
          originalReference: '',
        ));
  }

  Future<void> _pickOriginalDate() async {
    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _form.originalDate,
      firstDate: DateTime(now.year - 5),
      // The original transaction cannot be in the future.
      lastDate: now,
    );
    if (picked != null) {
      setState(() => _form = _form.copyWith(originalDate: picked));
    }
  }

  void _start() {
    final String? serial = _terminal?.serialNumber;
    if (serial == null) return;

    // Controllers can hold text the form has not seen yet if the operator
    // pasted and tapped Start before onChanged fired.
    _form = _form.copyWith(
      merchantReference: _merchantReference.text,
      receiptTimeout: _receiptTimeout.text,
      originalReference: _originalReference.text,
      receiptNumber: _receiptNumber.text,
      originalTerminalId: _originalTerminalId.text,
    );

    final (TransactionFormState validated, TransactionRequest? request) =
        _form.validated(serial, allowReceiptTimeout: !_appToApp);
    setState(() => _form = validated);
    if (request != null) _controller.startTransaction(request);
  }

  @override
  Widget build(BuildContext context) {
    final TransactionState state = _controller.state;
    final bool busy = state.isBusy;

    // The date field is read-only and driven entirely by the picker, so its
    // text is set from the form rather than typed into.
    _originalDate.text = _form.originalDateLabel;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ECR'),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
        actions: <Widget>[
          IconButton(
            key: const Key('terminals'),
            icon: const Icon(Icons.storage),
            tooltip: 'Terminals',
            onPressed: () async {
              await widget.onManageTerminals();
              await _reloadTerminals();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            Dropdown<EcrTransactionType>(
              fieldKey: const Key('transactionType'),
              label: 'Transaction type',
              options: _controller.availableTypes,
              selected: _form.type,
              enabled: !busy,
              labelOf: (EcrTransactionType type) => type.displayName,
              // Switching type resets the choices that no longer apply, so a
              // terminal id or code left over cannot travel with the next one.
              onSelected: (EcrTransactionType type) {
                _receiptNumber.clear();
                _originalReference.clear();
                _merchantReference.clear();
                _originalTerminalId.clear();
                setState(() => _form = TransactionFormState(type: type));
              },
            ),
            const SizedBox(height: 16),

            if (_form.showMerchantReference) ...<Widget>[
              TextField(
                key: const Key('saleMerchantReference'),
                enabled: !busy,
                controller: _merchantReference,
                inputFormatters: <TextInputFormatter>[
                  LengthLimitingTextInputFormatter(32),
                ],
                onChanged: (String value) =>
                    _form = _form.copyWith(merchantReference: value),
                decoration: InputDecoration(
                  labelText: 'Merchant reference',
                  helperText:
                      'Optional. Your order or basket id; leave blank to auto-generate',
                  border: const OutlineInputBorder(),
                  errorText: _form.errors.merchantReference,
                ),
              ),
              const SizedBox(height: 16),
            ],

            if (_form.showReceiptTimeout && !_appToApp) ...<Widget>[
              TextField(
                key: const Key('receiptTimeout'),
                enabled: !busy,
                controller: _receiptTimeout,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                onChanged: (String value) =>
                    _form = _form.copyWith(receiptTimeout: value),
                decoration: InputDecoration(
                  labelText: 'Result screen (seconds)',
                  helperText: 'Optional, ${EcrReceiptTimeout.minSeconds}–'
                      '${EcrReceiptTimeout.maxSeconds}. Blank keeps the '
                      "terminal's ${EcrReceiptTimeout.defaultSeconds} s. "
                      'Settlement uses it too',
                  border: const OutlineInputBorder(),
                  errorText: _form.errors.receiptTimeout,
                ),
              ),
              const SizedBox(height: 16),
            ],

            AmountField(
              digits: _form.amountDigits,
              onDigitsChange: (String digits) =>
                  setState(() => _form = _form.copyWith(amountDigits: digits)),
              enabled: !busy && _form.type.requiresAmount,
              label: 'Amount (OMR)',
              errorMessage: _form.errors.amount,
              supportingText: switch (_form.type) {
                _ when _form.type.requiresAmount => null,
                EcrTransactionType.inquiry =>
                  'An inquiry only reads; nothing is charged',
                _ => "Uses the original transaction's amount",
              },
            ),
            const SizedBox(height: 16),

            // An inquiry can name its transaction either way. The reference is
            // the one that still works after an answer that never arrived,
            // since the receipt number was in that answer.
            if (_form.showReferenceSwitch) ...<Widget>[
              Row(
                children: <Widget>[
                  Switch(
                    key: const Key('lookUpByReference'),
                    value: _form.lookUpByReference,
                    onChanged: busy
                        ? null
                        : (bool on) {
                            _receiptNumber.clear();
                            _originalReference.clear();
                            setState(() => _form = _form.copyWith(
                                  lookUpByReference: on,
                                  receiptNumber: '',
                                  originalReference: '',
                                  errors: const FormErrors(),
                                ));
                          },
                  ),
                  const SizedBox(width: 12),
                  const Text('Look up by reference'),
                ],
              ),
              const SizedBox(height: 8),
            ],

            if (_form.looksUpByReference) ...<Widget>[
              TextField(
                key: const Key('merchantReference'),
                enabled: !busy,
                controller: _originalReference,
                inputFormatters: <TextInputFormatter>[
                  LengthLimitingTextInputFormatter(32),
                ],
                onChanged: (String value) =>
                    _form = _form.copyWith(originalReference: value),
                decoration: InputDecoration(
                  labelText: 'Original merchant reference',
                  helperText:
                      'Reference of the transaction to look up. '
                      'This inquiry gets its own new merchant reference.',
                  border: const OutlineInputBorder(),
                  errorText: _form.errors.originalReference,
                ),
              ),
              const SizedBox(height: 16),
            ],

            if (_form.showReceiptNumber) ...<Widget>[
              TextField(
                key: const Key('receiptNumber'),
                enabled: !busy,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                controller: _receiptNumber,
                onChanged: (String value) =>
                    _form = _form.copyWith(receiptNumber: value),
                decoration: InputDecoration(
                  labelText: 'Receipt number',
                  helperText: 'Receipt number printed on the receipt',
                  border: const OutlineInputBorder(),
                  errorText: _form.errors.receiptNumber,
                ),
              ),
              const SizedBox(height: 16),
            ],

            if (_form.showOriginalDate) ...<Widget>[
              TextField(
                key: const Key('originalDate'),
                readOnly: true,
                enabled: !busy,
                controller: _originalDate,
                decoration: InputDecoration(
                  labelText: 'Original transaction date',
                  helperText: 'The day the original transaction was taken',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    key: const Key('pickDate'),
                    icon: const Icon(Icons.calendar_month),
                    onPressed: busy ? null : _pickOriginalDate,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // The Android example keeps the "different terminal" switch
            // commented out, so `showOriginalTerminal` is never true there and
            // no originalTerminalId is ever sent. Same here, deliberately: the
            // two apps have to send the same message.
            if (_form.showOriginalTerminal) ...<Widget>[
              TextField(
                key: const Key('originalTerminalId'),
                controller: _originalTerminalId,
                enabled: !busy,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                onChanged: (String value) =>
                    _form = _form.copyWith(originalTerminalId: value),
                decoration: InputDecoration(
                  labelText: 'Original terminal ID',
                  border: const OutlineInputBorder(),
                  errorText: _form.errors.originalTerminalId,
                ),
              ),
              const SizedBox(height: 16),
            ],

            if (_terminals.isEmpty)
              const Text(
                'No terminals registered yet. Add one from the Terminals screen.',
                key: Key('noTerminals'),
              )
            else
              Dropdown<Terminal>(
                fieldKey: const Key('posTerminal'),
                label: 'POS terminal',
                options: _terminals,
                selected: _terminal,
                enabled: !busy,
                labelOf: (Terminal terminal) => terminal.toString(),
                onSelected: (Terminal terminal) {
                  setState(() => _selectedSerial = terminal.serialNumber);
                  _controller.updateSelectedTerminal(terminal);
                },
              ),
            // What the terminal itself says, right under the choice that picked
            // it. The operator is looking here when they change terminals, and
            // the answer to "can this one take a sale" is no use three screens
            // away.
            if (_controller.signOn != null)
              _TerminalStatusLine(signOn: _controller.signOn!),
            if (_controller.selectedConfig != null) ...<Widget>[
              const SizedBox(height: 16),
              TerminalConfigCard(config: _controller.selectedConfig!),
            ],
            const SizedBox(height: 16),

            SizedBox(
              height: 52,
              child: FilledButton(
                key: const Key('start'),
                onPressed: (!busy &&
                        _terminal != null &&
                        (_controller.selectedConfig?.isReady ?? false))
                    ? _start
                    : null,
                child: Text(
                  _form.type == EcrTransactionType.inquiry
                      ? 'Look up transaction'
                      : 'Start transaction',
                ),
              ),
            ),

            // The terminal settles as soon as it is asked, so the cashier
            // confirms here first — the till's part of the merchant menu's
            // Yes/No.
            if (_controller.canSettle) ...<Widget>[
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  key: const Key('manualSettlement'),
                  onPressed: (!busy &&
                          _terminal != null &&
                          (_controller.selectedConfig?.isReady ?? false))
                      ? _confirmSettlement
                      : null,
                  child: const Text('Manual settlement'),
                ),
              ),
            ],

            if (busy) ...<Widget>[
              const SizedBox(height: 16),
              OperationCountdownBanner(
                status: state is TransactionChecking
                    ? 'Checking the terminal…'
                    : 'Waiting for the POS terminal…',
                timer: _controller.operationTimer,
              ),
            ],

            if (_controller.isOperationCancellable) ...<Widget>[
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  key: const Key('cancelOperation'),
                  onPressed: _controller.cancelOperation,
                  child: const Text('Cancel operation'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What the terminal itself says, under the dropdown that selected it.
///
/// Shown because the transaction-type list narrows itself from this, and a
/// dropdown that has quietly lost an entry is indistinguishable from a bug.
class _TerminalStatusLine extends StatelessWidget {
  const _TerminalStatusLine({required this.signOn});

  final TerminalSignOnState signOn;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? name = signOn.terminalCapabilities?.terminalName;
    final EcrTransport? transport = signOn.reportedTransport;

    final String text = (StringBuffer()
          ..write(switch (signOn) {
            TerminalAsking() => 'Asking the terminal…',
            TerminalReady() => 'Terminal ready',
            _ => 'Terminal not ready',
          })
          ..write(transport == null ? '' : ' · ${transportWords(transport)}')
          ..write(name == null || name.isEmpty ? '' : ' · $name'))
        .toString();

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        key: const Key('terminalStatus'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              SignOnDot(signOn: signOn),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: signOn is TerminalReady
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          SignOnSummary(signOn: signOn),
        ],
      ),
    );
  }
}
