/// Upstream's iOS 26 Liquid Glass tab bar stays off on the fork: it would
/// replace the nav cover button, the Library tab pills and the toast
/// positioning the fork draws itself. Reporting the bar unsupported also
/// hides its Settings toggle, and covers a restored `liquidGlassNav` pref.
const bool kForkHideGlassNav = true;
