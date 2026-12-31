import 'dart:ui' as ui;

class TexturePool<Key extends Object> {
  final _entries = <Key, ({ui.Image image, int users})>{};

  ui.Image acquire(Key key, ui.Image Function() bake) {
    final cached = _entries[key];
    final image = cached?.image ?? bake();
    _entries[key] = (image: image, users: (cached?.users ?? 0) + 1);
    return image;
  }

  void release(Key key) {
    final cached = _entries[key]!;
    if (cached.users == 1) {
      _entries.remove(key);
      cached.image.dispose();
    } else {
      _entries[key] = (image: cached.image, users: cached.users - 1);
    }
  }
}
