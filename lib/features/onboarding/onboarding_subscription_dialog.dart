part of 'onboarding_screen.dart';

/// Dialog de création d'abonnement au premier lancement
class _SubscriptionCreationDialog extends ConsumerStatefulWidget {
  const _SubscriptionCreationDialog({
    required this.onSaved,
    required this.onCancel,
  });

  final VoidCallback onSaved;
  final VoidCallback onCancel;

  @override
  ConsumerState<_SubscriptionCreationDialog> createState() =>
      _SubscriptionCreationDialogState();
}

class _SubscriptionCreationDialogState
    extends ConsumerState<_SubscriptionCreationDialog> {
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
  final _typeFocus = FocusNode();
  SubscriptionType _type = SubscriptionType.xtream;
  bool _obscurePassword = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nameFocus.requestFocus();
    });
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
    _typeFocus.dispose();
    super.dispose();
  }

  void _requestFocus(FocusNode focus) {
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) FocusScope.of(context).requestFocus(focus);
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final sub = Subscription(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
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
        isActive: true,
        createdAt: DateTime.now(),
      );

      await ref.read(subscriptionsProvider.notifier).addSubscription(sub);

      // Active l'abonnement et recharge les données
      await ref.read(subscriptionsProvider.notifier).setActive(sub.id);
      await ref.read(subscriptionsProvider.notifier).testConnection(sub);

      if (!mounted) return;
      widget.onSaved();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).onboardingCreateError('$e'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      backgroundColor: scheme.surfaceContainerHigh,
      title: Text(
        'Créer votre premier abonnement',
        style: TextStyle(color: scheme.onSurface, fontSize: 18),
      ),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. TYPE XTREAM / M3U (EN PREMIER) — SegmentedButton natif (touch + D-pad)
                  TvFocus(
                    focusNode: _typeFocus,
                    onKeyEvent: (node, event) {
                      if (event is! KeyDownEvent) return KeyEventResult.ignored;
                      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                        if (_type != SubscriptionType.m3u) {
                          setState(() => _type = SubscriptionType.m3u);
                          _requestFocus(_m3uFocus);
                        }
                        return KeyEventResult.handled;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                        if (_type != SubscriptionType.xtream) {
                          setState(() => _type = SubscriptionType.xtream);
                          _requestFocus(_baseUrlFocus);
                        }
                        return KeyEventResult.handled;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                        final nextFocus = _type == SubscriptionType.xtream
                            ? _baseUrlFocus
                            : _m3uFocus;
                        _requestFocus(nextFocus);
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Type de source',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<SubscriptionType>(
                          segments: [
                            const ButtonSegment(
                              value: SubscriptionType.xtream,
                              label: Text('Xtream Codes'),
                              icon: Icon(Icons.tv_outlined, size: 18),
                            ),
                            const ButtonSegment(
                              value: SubscriptionType.m3u,
                              label: Text('M3U Playlist'),
                              icon: Icon(
                                Icons.playlist_play_outlined,
                                size: 18,
                              ),
                            ),
                          ],
                          selected: {_type},
                          onSelectionChanged:
                              (Set<SubscriptionType> newSelection) {
                            setState(() => _type = newSelection.first);
                          },
                          style: ButtonStyle(
                            padding: WidgetStateProperty.all(
                              const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 14,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 2. NOM
                  TvFocus(
                    focusNode: _nameFocus,
                    onFocusChange: (hasFocus) {},
                    onKeyEvent: (node, event) {
                      if (event is! KeyDownEvent) return KeyEventResult.ignored;
                      if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                          event.logicalKey == LogicalKeyboardKey.enter ||
                          event.logicalKey == LogicalKeyboardKey.select ||
                          event.logicalKey == LogicalKeyboardKey.gameButtonA) {
                        _requestFocus(_typeFocus);
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextFormField(
                      controller: _nameController,
                      focusNode: _nameFocus,
                      decoration: const InputDecoration(
                        labelText: 'Nom de l\'abonnement',
                        prefixIcon: Icon(Icons.edit_outlined),
                        border: OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.next,
                      onEditingComplete: () => _requestFocus(_typeFocus),
                      validator: (v) => v!.isEmpty ? 'Obligatoire' : null,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 3. URL (selon type)
                  if (_type == SubscriptionType.xtream) ...[
                    TvFocus(
                      focusNode: _baseUrlFocus,
                      onKeyEvent: (node, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                            event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey == LogicalKeyboardKey.select ||
                            event.logicalKey ==
                                LogicalKeyboardKey.gameButtonA) {
                          _requestFocus(_usernameFocus);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                          _requestFocus(_typeFocus);
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextFormField(
                        controller: _baseUrlController,
                        focusNode: _baseUrlFocus,
                        decoration: const InputDecoration(
                          labelText: 'URL du serveur (baseUrl)',
                          prefixIcon: Icon(Icons.link_outlined),
                          border: OutlineInputBorder(),
                        ),
                        textInputAction: TextInputAction.next,
                        onEditingComplete: () => _requestFocus(_usernameFocus),
                        validator: (v) => v!.isEmpty ? 'Obligatoire' : null,
                      ),
                    ),
                  ] else ...[
                    TvFocus(
                      focusNode: _m3uFocus,
                      onKeyEvent: (node, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey == LogicalKeyboardKey.select ||
                            event.logicalKey == LogicalKeyboardKey.space ||
                            event.logicalKey ==
                                LogicalKeyboardKey.gameButtonA) {
                          _requestFocus(_submitFocus);
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextFormField(
                        controller: _m3uUrlController,
                        focusNode: _m3uFocus,
                        decoration: const InputDecoration(
                          labelText: 'URL Playlist M3U',
                          prefixIcon: Icon(Icons.playlist_play_outlined),
                          border: OutlineInputBorder(),
                        ),
                        textInputAction: TextInputAction.done,
                        validator: (v) => v!.isEmpty ? 'Obligatoire' : null,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),

                  // 4. USERNAME (Xtream seulement)
                  if (_type == SubscriptionType.xtream) ...[
                    TvFocus(
                      focusNode: _usernameFocus,
                      onKeyEvent: (node, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                            event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey == LogicalKeyboardKey.select ||
                            event.logicalKey ==
                                LogicalKeyboardKey.gameButtonA) {
                          _requestFocus(_passwordFocus);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                          _requestFocus(_baseUrlFocus);
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextFormField(
                        controller: _usernameController,
                        focusNode: _usernameFocus,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          prefixIcon: Icon(Icons.person_outlined),
                          border: OutlineInputBorder(),
                        ),
                        textInputAction: TextInputAction.next,
                        onEditingComplete: () => _requestFocus(_passwordFocus),
                        validator: (v) => v!.isEmpty ? 'Obligatoire' : null,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 5. PASSWORD (Xtream seulement)
                    TvFocus(
                      focusNode: _passwordFocus,
                      onKeyEvent: (node, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey == LogicalKeyboardKey.select ||
                            event.logicalKey == LogicalKeyboardKey.space ||
                            event.logicalKey ==
                                LogicalKeyboardKey.gameButtonA) {
                          _requestFocus(_submitFocus);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                          _requestFocus(_usernameFocus);
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextFormField(
                        controller: _passwordController,
                        focusNode: _passwordFocus,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outlined),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword
                                ? 'Afficher le mot de passe'
                                : 'Masquer le mot de passe',
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                          ),
                        ),
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        validator: (v) => v!.isEmpty ? 'Obligatoire' : null,
                      ),
                    ),
                  ] else ...[
                    TvFocus(
                      focusNode: _m3uFocus,
                      onKeyEvent: (node, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey == LogicalKeyboardKey.select ||
                            event.logicalKey == LogicalKeyboardKey.space ||
                            event.logicalKey ==
                                LogicalKeyboardKey.gameButtonA) {
                          _requestFocus(_submitFocus);
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextFormField(
                        controller: _m3uUrlController,
                        focusNode: _m3uFocus,
                        decoration: const InputDecoration(
                          labelText: 'URL Playlist M3U',
                          prefixIcon: Icon(Icons.playlist_play_outlined),
                          border: OutlineInputBorder(),
                        ),
                        textInputAction: TextInputAction.done,
                        validator: (v) => v!.isEmpty ? 'Obligatoire' : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TvFocus(
          focusNode: _submitFocus,
          autofocus: false,
          onActivate: _saving ? null : _save,
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.space ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA) {
              _save();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.escape ||
                event.logicalKey == LogicalKeyboardKey.gameButtonB) {
              widget.onCancel();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
              final prevFocus =
                  _type == SubscriptionType.xtream ? _passwordFocus : _m3uFocus;
              _requestFocus(prevFocus);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _saving ? null : widget.onCancel,
                child: Text(AppLocalizations.of(context).cancel),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(AppLocalizations.of(context).onboardingCreate),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
