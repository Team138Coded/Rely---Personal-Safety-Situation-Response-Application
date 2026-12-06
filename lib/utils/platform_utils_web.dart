/// Web build: there is no `dart:io` Platform, and earpiece/speaker routing
/// does not exist, so both probes are always false.
bool get isAndroid => false;

bool get isIOS => false;
