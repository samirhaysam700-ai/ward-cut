class UndoRedoStack<T> {
  UndoRedoStack(T initial, {this.maxHistory = 50}) : _current = initial;

  final int maxHistory;
  final List<T> _undoStack = [];
  final List<T> _redoStack = [];
  T _current;

  T get current => _current;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  int get undoCount => _undoStack.length;
  int get redoCount => _redoStack.length;

  void push(T nextState) {
    _undoStack.add(_current);
    if (_undoStack.length > maxHistory) {
      _undoStack.removeAt(0);
    }
    _current = nextState;
    _redoStack.clear();
  }

  T? undo() {
    if (!canUndo) return null;
    _redoStack.add(_current);
    _current = _undoStack.removeLast();
    return _current;
  }

  T? redo() {
    if (!canRedo) return null;
    _undoStack.add(_current);
    _current = _redoStack.removeLast();
    return _current;
  }

  void reset(T state) {
    _undoStack.clear();
    _redoStack.clear();
    _current = state;
  }
}
