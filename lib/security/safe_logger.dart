void safeLog(String message) {
  // Never log tokens, keys or personal data.
  assert(() {
    // debug only
    return true;
  }());
}
