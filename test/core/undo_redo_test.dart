import 'package:flutter_test/flutter_test.dart';
import 'package:ward_cut/core/undo/undo_redo_stack.dart';

void main() {
  test('UndoRedoStack supports 50 steps and clears redo on new push', () {
    final stack = UndoRedoStack<int>(0, maxHistory: 50);

    for (var i = 1; i <= 55; i++) {
      stack.push(i);
    }

    expect(stack.current, 55);
    expect(stack.undoCount, 50);
    expect(stack.canUndo, isTrue);
    expect(stack.canRedo, isFalse);

    // Undo 35 steps
    for (var i = 0; i < 35; i++) {
      stack.undo();
    }
    expect(stack.current, 20);
    expect(stack.redoCount, 35);

    // Redo 5 steps
    for (var i = 0; i < 5; i++) {
      stack.redo();
    }
    expect(stack.current, 25);

    // New edit clears redo stack
    stack.push(999);
    expect(stack.current, 999);
    expect(stack.canRedo, isFalse);
  });
}
