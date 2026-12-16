# xcas

xcas helps developers share compilation results between local Xcode builds.

## Language

**Cache domain**

The set of builds on one machine and Xcode build version that share a compilation cache.

**Mapping root**

The physical directory whose relative layout stays the same across equivalent checkouts.

**Cold build**

A build with both empty build intermediates and an empty compilation cache.
_Avoid_ calling a fresh checkout with a warm cache cold.

**Observed hit rate**

The fraction of reported cache lookups that succeeded. No observations means the rate is unknown.

**Device selector**

A platform name or device identifier chosen for a Flutter launch. A device serial alone does not establish its platform.

**Passthrough target**

The executable a caller selects to receive its arguments. Selecting a target does not imply that its builds can use the compilation cache.

**Project policy**

The nearest set of shared defaults for builds launched from a project directory.

**Recorded build**

A completed non-interactive build supervised by xcas. It may fail or finish without reporting any cache lookups.

**Observed build**

A recorded build with at least one reported cache lookup. Across builds, each lookup carries equal weight.
