part of 'subscriptions_screen.dart';

class _AddedSubscriptionDialog extends ConsumerStatefulWidget {
  const _AddedSubscriptionDialog({required this.subscription});

  final Subscription subscription;

  @override
  ConsumerState<_AddedSubscriptionDialog> createState() =>
      _AddedSubscriptionDialogState();
}

class _AddedSubscriptionDialogState
    extends ConsumerState<_AddedSubscriptionDialog> {
  bool _testing = false;
  bool _testFocused = false;
  bool _activateFocused = false;
  bool _cancelFocused = false;
  String? _result;
  final _testFocus = FocusNode();
  final _activateFocus = FocusNode();
  final _cancelFocus = FocusNode();

  @override
  void dispose() {
    _testFocus.dispose();
    _activateFocus.dispose();
    _cancelFocus.dispose();
    super.dispose();
  }

  KeyEventResult _handleNavigation(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (_testFocus.hasFocus) {
        (_testing ? _cancelFocus : _activateFocus).requestFocus();
      } else if (_activateFocus.hasFocus) {
        _cancelFocus.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (_cancelFocus.hasFocus) {
        (_testing ? _testFocus : _activateFocus).requestFocus();
      } else if (_activateFocus.hasFocus) {
        _testFocus.requestFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _test() async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _result = null;
    });
    try {
      await ref.read(subscriptionsProvider.notifier).testConnection(
            widget.subscription,
          );
      if (!mounted) return;
      final updated = ref
          .read(subscriptionsProvider)
          .where((sub) => sub.id == widget.subscription.id)
          .firstOrNull;
      final l = AppLocalizations.of(context);
      final message = switch (updated?.lastTestResult) {
        TestResultStatus.success => l.subscriptionTestSuccess,
        TestResultStatus.error => ConnectionErrorAnalyzer.analyze(
            updated?.lastTestError ?? '',
            type: widget.subscription.type,
            l: l,
          ).message,
        _ => l.subscriptionTestUnavailable,
      };
      setState(() => _result = message);
    } catch (e, st) {
      LoggerService.instance.error(
        'AddedSubscriptionDialog.test failed',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        final l = AppLocalizations.of(context);
        setState(() => _result = l.subscriptionTestError);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l.subscriptionAdded),
      content: SingleChildScrollView(
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: _handleNavigation,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.subscriptionAddedHelp(widget.subscription.name)),
              if (_testing || _result != null) ...[
                const SizedBox(height: 16),
                Text(_testing ? l.subscriptionTestRunning : _result!),
              ],
              const SizedBox(height: 16),
              TvFocus(
                autofocus: true,
                focusNode: _testFocus,
                onFocusChange: (focused) {
                  if (mounted) setState(() => _testFocused = focused);
                },
                onActivate: _testing ? null : _test,
                child: ExcludeFocus(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: _testFocused
                          ? scheme.secondaryContainer
                          : Colors.transparent,
                      foregroundColor:
                          _testFocused ? scheme.onSecondaryContainer : null,
                      minimumSize: const Size.fromHeight(64),
                    ),
                    onPressed: _testing ? null : _test,
                    child: Text(l.subscriptionTestAction),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TvFocus(
                focusNode: _activateFocus,
                onFocusChange: (focused) {
                  if (mounted) setState(() => _activateFocused = focused);
                },
                onActivate:
                    _testing ? null : () => Navigator.pop(context, true),
                child: ExcludeFocus(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _activateFocused
                          ? scheme.secondaryContainer
                          : scheme.primary,
                      foregroundColor:
                          _activateFocused ? scheme.onSecondaryContainer : null,
                      minimumSize: const Size.fromHeight(64),
                    ),
                    onPressed:
                        _testing ? null : () => Navigator.pop(context, true),
                    child: Text(l.subscriptionActivate),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TvFocus(
                focusNode: _cancelFocus,
                onFocusChange: (focused) {
                  if (mounted) setState(() => _cancelFocused = focused);
                },
                onActivate: () => Navigator.pop(context, false),
                child: ExcludeFocus(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: _cancelFocused
                          ? scheme.surfaceContainerHigh
                          : Colors.transparent,
                      minimumSize: const Size.fromHeight(64),
                    ),
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(l.cancel),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubscriptionFormDialog extends ConsumerStatefulWidget {
  final Subscription? subscription;

  const _SubscriptionFormDialog({this.subscription});

  @override
  ConsumerState<_SubscriptionFormDialog> createState() =>
      _SubscriptionFormDialogState();
}

class _SubscriptionFormDialogState
    extends ConsumerState<_SubscriptionFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _baseUrlController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _m3uUrlController = TextEditingController();
  final _nameFocus = FocusNode();
  final _baseUrlFocus = FocusNode();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _m3uFocus = FocusNode();
  final _submitFocus = FocusNode();
  final _typeKey = GlobalKey();
  late final Map<FocusNode, GlobalKey> _fieldKeys;
  SubscriptionType _type = SubscriptionType.xtream;
  bool _obscurePassword = true;
  bool _saving = false;
  FocusNode? _editingFocus;
  double _keyboardInset = 0;

  @override
  void initState() {
    super.initState();
    if (widget.subscription != null) {
      final sub = widget.subscription!;
      _nameController.text = sub.name;
      _type = sub.type;
      _baseUrlController.text = sub.baseUrl ?? '';
      _usernameController.text = sub.username ?? '';
      _passwordController.text = sub.password ?? '';
      _m3uUrlController.text = sub.m3uUrl ?? '';
    }
    _fieldKeys = {
      for (final focus in [
        _nameFocus,
        _baseUrlFocus,
        _usernameFocus,
        _passwordFocus,
        _m3uFocus,
      ])
        focus: GlobalKey(),
    };
    for (final focus in _fieldKeys.keys) {
      focus.onKeyEvent = _handleTextFieldKey;
      focus.addListener(() {
        if (!mounted) return;
        if (focus.hasPrimaryFocus) {
          _scheduleEnsureVisible(focus);
        } else if (!focus.hasFocus && _editingFocus == focus) {
          setState(() => _editingFocus = null);
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset > _keyboardInset) {
      for (final focus in _fieldKeys.keys) {
        if (focus.hasPrimaryFocus) _scheduleEnsureVisible(focus);
      }
    }
    _keyboardInset = inset;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _baseUrlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _m3uUrlController.dispose();
    _nameFocus.dispose();
    _baseUrlFocus.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _m3uFocus.dispose();
    _submitFocus.dispose();
    super.dispose();
  }

  void _requestFocus(FocusNode focus) {
    if (mounted) focus.requestFocus();
  }

  void _ensureVisible(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.5,
      duration: const Duration(milliseconds: 120),
    );
  }

  void _scheduleEnsureVisible(FocusNode focus) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && focus.hasPrimaryFocus) {
        _ensureVisible(_fieldKeys[focus]!);
      }
    });
  }

  KeyEventResult _handleTextFieldKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final mode = ref.read(tvModeNotifierProvider);
    final key = event.logicalKey;
    if (!mode.enabled) return KeyEventResult.ignored;
    if (_editingFocus == node) {
      if (key == LogicalKeyboardKey.escape ||
          key == LogicalKeyboardKey.goBack ||
          key == LogicalKeyboardKey.gameButtonB) {
        setState(() => _editingFocus = null);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.gameButtonA) {
        SystemChannels.textInput.invokeMethod<void>('TextInput.show');
        return KeyEventResult.handled;
      }
      if (key != LogicalKeyboardKey.arrowUp &&
          key != LogicalKeyboardKey.arrowDown) {
        return KeyEventResult.ignored;
      }
      setState(() => _editingFocus = null);
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      if (key == LogicalKeyboardKey.arrowDown && node == _baseUrlFocus) {
        _requestFocus(_usernameFocus);
      } else if (key == LogicalKeyboardKey.arrowDown &&
          node == _usernameFocus) {
        _requestFocus(_passwordFocus);
      } else if (key == LogicalKeyboardKey.arrowUp && node == _usernameFocus) {
        _requestFocus(_baseUrlFocus);
      } else if (key == LogicalKeyboardKey.arrowUp && node == _passwordFocus) {
        _requestFocus(_usernameFocus);
      } else if (key == LogicalKeyboardKey.arrowDown &&
          (node == _passwordFocus || node == _m3uFocus)) {
        _requestFocus(_submitFocus);
      } else {
        node.focusInDirection(
          switch (key) {
            LogicalKeyboardKey.arrowUp => TraversalDirection.up,
            LogicalKeyboardKey.arrowDown => TraversalDirection.down,
            LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
            _ => TraversalDirection.right,
          },
        );
      }
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.select ||
            key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.gameButtonA)) {
      setState(() => _editingFocus = node);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildTvTextField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required FocusNode nextFocusNode,
    required String labelText,
    required String? Function(String?) validator,
    TextInputType keyboardType = TextInputType.text,
    bool obscureText = false,
    Widget? suffixIcon,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return ListenableBuilder(
      listenable: ref.read(tvModeNotifierProvider),
      builder: (context, _) {
        final tvMode = ref.read(tvModeNotifierProvider).enabled;
        final scheme = Theme.of(context).colorScheme;
        return TextFormField(
          key: _fieldKeys[focusNode],
          controller: controller,
          focusNode: focusNode,
          readOnly: tvMode && _editingFocus != focusNode,
          decoration: InputDecoration(
            labelText: labelText,
            suffixIcon: suffixIcon,
            border: tvMode ? const OutlineInputBorder() : null,
            focusedBorder: tvMode
                ? OutlineInputBorder(
                    borderSide: BorderSide(color: scheme.primary, width: 3),
                  )
                : null,
          ),
          keyboardType: keyboardType,
          obscureText: obscureText,
          inputFormatters: inputFormatters,
          textInputAction: TextInputAction.next,
          onTap: () {
            if (tvMode && _editingFocus != focusNode) {
              setState(() => _editingFocus = focusNode);
            }
          },
          onEditingComplete: () {
            if (_editingFocus == focusNode) {
              setState(() => _editingFocus = null);
            }
            _requestFocus(nextFocusNode);
          },
          validator: validator,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final isEditing = widget.subscription != null;

    final nextAfterName =
        _type == SubscriptionType.xtream ? _baseUrlFocus : _m3uFocus;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      insetAnimationDuration: Duration.zero,
      child: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isEditing
                        ? l.subscriptionEditTitle
                        : l.subscriptionNewTitle,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  _buildTvTextField(
                    controller: _nameController,
                    focusNode: _nameFocus,
                    nextFocusNode: nextAfterName,
                    labelText: l.subscriptionName,
                    validator: (v) => v!.isEmpty ? l.profileRequired : null,
                  ),
                  const SizedBox(height: 16),
                  Focus(
                    canRequestFocus: false,
                    onFocusChange: (focused) {
                      if (focused && ref.read(tvModeNotifierProvider).enabled) {
                        _ensureVisible(_typeKey);
                      }
                    },
                    child: SegmentedButton<SubscriptionType>(
                      key: _typeKey,
                      segments: [
                        ButtonSegment(
                          value: SubscriptionType.xtream,
                          label: Text(l.xtreamCodes),
                        ),
                        ButtonSegment(
                          value: SubscriptionType.m3u,
                          label: Text(l.m3uPlaylist),
                        ),
                      ],
                      selected: {_type},
                      onSelectionChanged: (Set<SubscriptionType> newSelection) {
                        setState(() => _type = newSelection.first);
                      },
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 3. CHAMPS SELON TYPE
                  if (_type == SubscriptionType.xtream) ...[
                    _buildTvTextField(
                      controller: _baseUrlController,
                      focusNode: _baseUrlFocus,
                      nextFocusNode: _usernameFocus,
                      labelText: l.serverUrlPlaceholder,
                      validator: (v) => v!.isEmpty ? l.profileRequired : null,
                    ),
                    const SizedBox(height: 16),
                    _buildTvTextField(
                      controller: _usernameController,
                      focusNode: _usernameFocus,
                      nextFocusNode: _passwordFocus,
                      labelText: l.subscriptionUsername,
                      validator: (v) => v!.isEmpty ? l.profileRequired : null,
                    ),
                    const SizedBox(height: 16),
                    _buildTvTextField(
                      controller: _passwordController,
                      focusNode: _passwordFocus,
                      nextFocusNode: _submitFocus,
                      labelText: l.subscriptionPassword,
                      obscureText: _obscurePassword,
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? l.subscriptionShowPassword
                            : l.subscriptionHidePassword,
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                      validator: (v) => v!.isEmpty ? l.profileRequired : null,
                    ),
                  ] else ...[
                    _buildTvTextField(
                      controller: _m3uUrlController,
                      focusNode: _m3uFocus,
                      nextFocusNode: _submitFocus,
                      labelText: l.m3uPlaylistUrl,
                      validator: (v) => v!.isEmpty ? l.profileRequired : null,
                    ),
                  ],
                  const SizedBox(height: 16),
                  OverflowBar(
                    alignment: MainAxisAlignment.end,
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed:
                            _saving ? null : () => Navigator.pop(context),
                        child: Text(l.cancel),
                      ),
                      FilledButton(
                        focusNode: _submitFocus,
                        onPressed: _saving ? null : _save,
                        child: Text(
                          isEditing ? l.profileSaveAction : l.subscriptionAdd,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final formState = _formKey.currentState;
    if (formState == null) return;
    if (!formState.validate()) {
      final focus = _nameController.text.isEmpty
          ? _nameFocus
          : _type == SubscriptionType.m3u
              ? _m3uFocus
              : _baseUrlController.text.isEmpty
                  ? _baseUrlFocus
                  : _usernameController.text.isEmpty
                      ? _usernameFocus
                      : _passwordFocus;
      _requestFocus(focus);
      return;
    }
    setState(() => _saving = true);

    final id = widget.subscription?.id ??
        DateTime.now().millisecondsSinceEpoch.toString();
    final sub = widget.subscription?.copyWith(
          id: id,
          name: _nameController.text.trim(),
          type: _type,
          baseUrl: _type == SubscriptionType.xtream
              ? _baseUrlController.text.trim()
              : null,
          username: _type == SubscriptionType.xtream
              ? _usernameController.text.trim()
              : null,
          password: _type == SubscriptionType.xtream
              ? _passwordController.text.trim()
              : null,
          m3uUrl: _type == SubscriptionType.m3u
              ? _m3uUrlController.text.trim()
              : null,
        ) ??
        Subscription(
          id: id,
          name: _nameController.text.trim(),
          type: _type,
          baseUrl: _type == SubscriptionType.xtream
              ? _baseUrlController.text.trim()
              : null,
          username: _type == SubscriptionType.xtream
              ? _usernameController.text.trim()
              : null,
          password: _type == SubscriptionType.xtream
              ? _passwordController.text.trim()
              : null,
          m3uUrl: _type == SubscriptionType.m3u
              ? _m3uUrlController.text.trim()
              : null,
          isActive: widget.subscription?.isActive ?? false,
          createdAt: widget.subscription?.createdAt ?? DateTime.now(),
        );

    try {
      if (widget.subscription != null) {
        await ref.read(subscriptionsProvider.notifier).updateSubscription(sub);
      } else {
        await ref.read(subscriptionsProvider.notifier).addSubscription(sub);
      }
      if (mounted) Navigator.pop(context, sub);
    } catch (e, st) {
      LoggerService.instance.error(
        '_SubscriptionFormDialog._save failed',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        final l = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.errorSaving)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
