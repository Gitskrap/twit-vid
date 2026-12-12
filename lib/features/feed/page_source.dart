/// Continuations are opaque and valid only for the endpoint that issued them.
enum PageSource { timeline, search, public }

typedef PageCursor = ({PageSource source, String? token});

extension ScopedCursor on PageCursor {
  String? forSource(PageSource target) => source == target ? token : null;
  bool get hasMore => token != null && token!.isNotEmpty;
}
