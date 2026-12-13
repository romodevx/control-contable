import 'package:control_contable/core/forms/money_suggestions.dart';
import 'package:control_contable/core/forms/typed_field_controllers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MoneySuggestions suggestions;
  late MoneyFieldController field;

  setUp(() {
    suggestions = MoneySuggestions();
    field = MoneyFieldController(label: 'IVA');
  });

  tearDown(() => field.dispose());

  test("a suggested value is not the user's", () {
    suggestions.suggest(field, 8000);

    expect(field.text.text, isNotEmpty);
    expect(suggestions.isUsers(field), isFalse);
  });

  test("a typed value is the user's and survives new suggestions", () {
    suggestions.suggest(field, 8000);
    field.text.text = '12.34';

    suggestions.suggest(field, 9000);

    expect(suggestions.isUsers(field), isTrue);
    expect(field.text.text, '12.34');
  });

  test("an empty field is never the user's", () {
    expect(suggestions.isUsers(field), isFalse);
  });
}
