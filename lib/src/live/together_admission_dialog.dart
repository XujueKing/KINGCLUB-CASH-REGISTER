import 'dart:async';

import 'package:flutter/material.dart';

import '../scan_icon.dart';

import '../auth/staff_auth_controller.dart';
import '../hardware/scanner_input.dart';
import '../strings.dart';
import '../network/ccsop_client.dart';
import 'together_admission.dart';

class TogetherAdmissionDialog extends StatefulWidget {
  const TogetherAdmissionDialog({
    super.key,
    required this.auth,
    required this.language,
    this.scannerEvents,
  });
  final StaffAuthController auth;
  final UiLanguage language;
  final Stream<String>? scannerEvents;
  @override
  State<TogetherAdmissionDialog> createState() =>
      _TogetherAdmissionDialogState();
}

class _TogetherAdmissionDialogState extends State<TogetherAdmissionDialog>
    with WidgetsBindingObserver {
  final code = TextEditingController();
  final focus = FocusNode();
  StreamSubscription<String>? scanner;
  Timer? debounce;
  TogetherAdmission? receipt;
  bool busy = false, foreground = true;
  String? failure;
  int epoch = 0;
  String t(String key) => tr(widget.language, key);
  bool get allowed =>
      widget.auth.session?.permissions.contains('together.admit') == true;
  @override
  void initState() {
    super.initState();
    foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.auth.addListener(invalidate);
    scanner = (widget.scannerEvents ?? ScannerInput.codes).listen(
      (value) {
        if (mounted &&
            foreground &&
            !busy &&
            allowed &&
            ModalRoute.of(context)?.isCurrent == true) {
          unawaited(scan(value.trim()));
        }
      },
      onError: (Object _) {
        if (mounted && foreground && !busy) {
          setState(() {
            receipt = null;
            failure = 'togetherAdmissionFailed';
          });
        }
      },
    );
  }

  void invalidate() {
    epoch++;
    debounce?.cancel();
    code.clear();
    if (mounted) {
      setState(() {
        receipt = null;
        busy = false;
        failure = null;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    invalidate();
  }

  Future<void> scan(String value) async {
    if (busy || !foreground || !allowed || value.isEmpty) return;
    debounce?.cancel();
    code.clear();
    setState(() {
      receipt = null;
      failure = null;
    });
    if (!TogetherAdmission.codePattern.hasMatch(value)) {
      setState(() => failure = 'togetherAdmissionInvalid');
      return;
    }
    final current = ++epoch, session = widget.auth.session;
    bool valid() =>
        mounted &&
        foreground &&
        current == epoch &&
        identical(session, widget.auth.session);
    setState(() => busy = true);
    try {
      final result = await widget.auth.consumeTogetherAdmission(value);
      if (valid()) setState(() => receipt = result);
    } on CcsopFailure catch (error) {
      if (valid()) {
        setState(
          () => failure = switch (error.code) {
            'PARTY_ALLOCATION_REQUIRED' => 'togetherAdmissionNoTable',
            'TOGETHER_ADMISSION_NOT_USABLE' => 'togetherAdmissionInvalid',
            _ => 'togetherAdmissionFailed',
          },
        );
      }
    } catch (_) {
      if (valid()) setState(() => failure = 'togetherAdmissionFailed');
    } finally {
      if (valid()) {
        setState(() => busy = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (valid() && ModalRoute.of(context)?.isCurrent == true) {
            focus.requestFocus();
          }
        });
      }
    }
  }

  @override
  void dispose() {
    epoch++;
    debounce?.cancel();
    unawaited(scanner?.cancel());
    widget.auth.removeListener(invalidate);
    WidgetsBinding.instance.removeObserver(this);
    code.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('togetherAdmission')),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(allowed ? t('togetherAdmissionHelp') : t('staffAuthFailure')),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('together-admission-code'),
              controller: code,
              focusNode: focus,
              autofocus: true,
              obscureText: true,
              enabled: allowed && foreground && !busy,
              keyboardType: TextInputType.none,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(prefixIcon: ScanIcon()),
              onSubmitted: (value) => unawaited(scan(value.trim())),
              onEditingComplete: () {},
              onChanged: (value) {
                debounce?.cancel();
                setState(() {
                  receipt = null;
                  failure = null;
                });
                if (TogetherAdmission.codePattern.hasMatch(value.trim())) {
                  debounce = Timer(
                    const Duration(milliseconds: 150),
                    () => unawaited(scan(value.trim())),
                  );
                }
              },
            ),
            const SizedBox(height: 16),
            if (busy) const LinearProgressIndicator(),
            if (failure != null)
              Text(
                t(failure!),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.bold,
                ),
              ),
            if (receipt case final ticket?) ...[
              Text(
                t(
                  ticket.replayed
                      ? 'togetherAdmissionRepeated'
                      : 'togetherAdmissionSuccess',
                ),
                style: TextStyle(
                  color: ticket.replayed
                      ? Colors.orange.shade800
                      : Colors.green.shade700,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              if (ticket.theme != null)
                Text(
                  ticket.theme!,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              if (ticket.assignedTable != null)
                Text(
                  [
                    ticket.assignedTable!,
                    if (ticket.seatIndex != null)
                      "${t('togetherAdmissionSeat')} ${ticket.seatIndex! + 1}",
                  ].join(' · '),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                "${t('togetherAdmissionTime')} ${ticket.usedAt.toLocal().toString().split('.').first}",
              ),
              Text(
                "${t('togetherAdmissionTicket')} ${ticket.bookingRef}",
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('togetherAdmissionClose')),
      ),
    ],
  );
}
