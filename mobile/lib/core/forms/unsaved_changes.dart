import 'package:control_contable/core/forms/form_controller.dart';
import 'package:flutter/widgets.dart';

/// The forms open on one page, so the page can ask before it is left with
/// unsaved changes (a Cobalto settings page: Mi cuenta's name, the inline
/// editors of Contribuyentes).
///
/// A form joins with [track] while it is on screen and leaves with
/// [untrack]; the page reads [isDirty] when the user leaves.
class UnsavedChanges {
  final Set<AppFormController> _forms = {};

  /// Whether any tracked form holds a change not saved yet.
  bool get isDirty => _forms.any((form) => form.isDirty);

  /// Starts watching [form].
  void track(AppFormController form) => _forms.add(form);

  /// Stops watching [form] (closed or disposed).
  void untrack(AppFormController form) => _forms.remove(form);
}

/// Hands an [UnsavedChanges] to the forms below it. Without one (the old
/// look) forms track nothing.
class UnsavedChangesScope extends InheritedWidget {
  /// Shares [changes] with [child].
  const new({required this.changes, required super.child, super.key});

  /// The page's registry.
  final UnsavedChanges changes;

  /// The registry above [context], if any.
  static UnsavedChanges? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<UnsavedChangesScope>()?.changes;

  @override
  bool updateShouldNotify(UnsavedChangesScope oldWidget) =>
      !identical(changes, oldWidget.changes);
}
