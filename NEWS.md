v0.3.0
------
 - improved query language
 - tree query optimizations
 - remove parsitter.jl CLI
 - many bugfixes
 - rewritten documentation
- Breaking changes:
  - The minimum Julia version is now `v1.13`.
  - Query node types can be lists joined by `|`. Node value comparison for types must not use `==`
  - generated queries are rooted at the construct, not at sources, so they match at more places
  - `get_capture` returns a bare value or a vector, and no longer throws on several values
  - query generation: identifiers are now X or var instead of `name_<random>`, so printed generated code looks different.
  - `merge!` for `::MultiDict`, the CLI and the `NTuple` method have been removed
  - new exports: `strip_space`, `parse_code_to_xml_tree`, `TreeQueryExpr`, `TreeQueryNode`, `QueryLanguage`

v0.2.7
------
 - remove legacy language mappings in code
 - more bugfixes

v0.2.6
------
 - critical bugfixes

v0.2.5
------
 - ship prebuilt tree-sitter grammar libraries (`tree-sitter-grammars` artifact); no C compiler
   is needed at runtime and grammars are no longer recompiled on every parse
 - resolve artifact paths at runtime (fixes relocated depots, e.g. PackageCompiler apps)
 - drop the grammar source artifacts

v0.2.4
------
 - move language .toml files to artifacts
 - fixes in documentation

v0.2.3
------
 - add tree-sitter artifacts

v0.2.2
------
 - improved Python support
 - improved `:strict` querying method

v0.2.1
------
 - portability improvements (macOS, windows)

v0.2.0
------
 - high-level query language
 - `:speculative` i.e. first match query support
 - Package tests with Aqua.jl
 - Add public API
 - Bug fixes and performance improvements

v0.1.0
------
 - Initial release
 - Support for parsing R, Python, Julia, C, C#
 - low-level queries i.e. tree matching
