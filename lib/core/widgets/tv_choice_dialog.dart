import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_list_row.dart';

/// Une entrée de [showTvChoiceDialog].
class TvChoice<T> {
  const TvChoice(this.value, this.label);

  final T value;
  final String label;
}

/// Sélecteur à choix unique utilisable à la télécommande (remplace les menus
/// déroulants Material, dont le focus n'est pas lisible sur une TV).
///
/// Le focus initial est sur le choix actuel ; renvoie `null` si l'utilisateur
/// ferme la boîte avec Retour.
Future<T?> showTvChoiceDialog<T>({
  required BuildContext context,
  required String title,
  required List<TvChoice<T>> choices,
  required T selected,
}) {
  return showDialog<T>(
    context: context,
    builder: (dialogContext) {
      final scheme = Theme.of(dialogContext).colorScheme;
      return Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text(
                    title,
                    style: Theme.of(dialogContext).textTheme.titleLarge,
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final choice in choices)
                        TvListRow(
                          autofocus: choice.value == selected,
                          onActivate: () =>
                              Navigator.pop(dialogContext, choice.value),
                          child: ListTile(
                            leading: Icon(
                              choice.value == selected
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: choice.value == selected
                                  ? scheme.primary
                                  : null,
                            ),
                            title: Text(choice.label),
                            onTap: () =>
                                Navigator.pop(dialogContext, choice.value),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
