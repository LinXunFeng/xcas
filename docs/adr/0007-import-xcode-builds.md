# Import Xcode builds when querying statistics

Flutter owns interactive sessions, so the wrapper cannot observe every native build. Import completed Xcode builds using the configured cache domain and retain only the same sanitized fields as supervised builds. Match overlapping sources by project, Xcode build ID and time containment, keeping the wrapper's duration and exit code.
