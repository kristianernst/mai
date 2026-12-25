def path(tokens):
    def plain(s):
        for prefix in ('fallback:play','follow:replay','follow:steer','follow:name(','follow:more','recall:find'):
            if s.startswith(prefix): return prefix.rstrip('(')
        return s.replace('Mai.ListenerRouter.Reference.', '')
    return ' > '.join(plain(s) for s in tokens)
