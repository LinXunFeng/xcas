# Share compiler results within one Xcode build version

Xcode owns cache keys and invalidation. We isolate the store by Xcode build version and leave build products and DerivedData private to each checkout, so independent builds can share native compiler results without modifying dependency graphs or reusing signed products. This trades cross-machine reuse for a local lifecycle with no service or credentials.
