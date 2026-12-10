using Artifacts

public Directory, File, Code, ParseResult, parse

"""
    struct Directory
        name::String
    end

Wrapper object around a directory name or path.
"""
struct Directory
    name::String
end

"""
    struct File
        name::String
    end

Wrapper object around a file name or path.
"""
struct File
    name::String
end

"""
    struct Code
        code::String
    end

Wrapper object around a string that is supposed to contain code.
"""
struct Code
    code::String
end

"""
    struct ParseResult
        file::Union{Nothing, String}
        parsed::String
        has_errors::Bool
    end

Parsing result object. It is returned from parsing `::Code` and `::File` objects.
`has_errors` is true when the source has a syntax error or the parser cannot run.
`parsed` still holds the recovered XML tree when tree-sitter produced one.
"""
struct ParseResult
    file::Union{Nothing, String}
    parsed::String
    has_errors::Bool
end

"""
Checks that a language is available.
"""
function check_language(language, languages)
    return if !in(language, languages)
        throw(ArgumentError("Unrecognized language $language. Supported: $languages"))
    end
end

"""
Get a list of language names, as defined in the `parsitter_name` field of the
`<language>.toml` ParSitter language map file. It represents the name of the
language in ParSitter.
"""
_tree_sitter_language_names() = LANGUAGES

_shared_lib_ext() = Sys.iswindows() ? "dll" : Sys.isapple() ? "dylib" : "so"

# Artifact paths are resolved at call time, never at precompilation/sysimage build
# time, so that relocated depots (e.g. PackageCompiler apps) find the artifacts.
function _tree_sitter_bin_path()
    return try
        joinpath(artifact"tree-sitter", Sys.iswindows() ? "tree-sitter.exe" : "tree-sitter")
    catch e
        error("No tree-sitter binary artifact found. Supported are `linux`, `macos` (x86_64/aarch64), `windows` (x86_64)\n$e")
    end
end

function _tree_sitter_lib_path(language::String)
    supported_languages = _tree_sitter_language_names()
    check_language(language, supported_languages)
    grammars = try
        artifact"tree-sitter-grammars"
    catch e
        error("No tree-sitter grammars artifact found. Supported are `linux`, `macos` (x86_64/aarch64), `windows` (x86_64)\n$e")
    end
    return joinpath(grammars, "$language.$(_shared_lib_ext())"), language
end

# Returns a tree-sitter command. Uses a prebuilt grammar library (`--lib-path`)
# so that no C compiler is needed and no grammar is compiled at parse time.
function _make_parse_file_cmd(file::String, language::String)
    tree_sitter_bin_path = _tree_sitter_bin_path()
    lib_path, lang_name = _tree_sitter_lib_path(language)
    cmd = `$tree_sitter_bin_path parse -q -x --lib-path $lib_path --lang-name $lang_name $(file)`
    pipeline(cmd, stderr = devnull)
end

# `--paths` reads the file list, so one process can parse a whole directory
# without putting every path on the command line.
function _make_parse_paths_cmd(listfile::String, language::String)
    tree_sitter_bin_path = _tree_sitter_bin_path()
    lib_path, lang_name = _tree_sitter_lib_path(language)
    cmd = `$tree_sitter_bin_path parse -q -x --lib-path $lib_path --lang-name $lang_name --paths $listfile`
    pipeline(cmd, stderr = devnull)
end

# tree-sitter writes the path into the XML attribute without escaping.
_xml_safe_path(path) = !occursin(r"[&<>\"'\r\n]", path)

_xml_unescape(text) = replace(
    text,
    "&quot;" => "\"",
    "&apos;" => "'",
    "&lt;" => "<",
    "&gt;" => ">",
    "&amp;" => "&",
)

# Pull each `<source>` element out of a combined document. Text is escaped by
# tree-sitter, so a literal `</source>` in the program cannot close the tag.
function _source_fragments(xml::AbstractString)
    fragments = Tuple{String, String}[]
    pos = 1
    while true
        start = findnext("<source ", xml, pos)
        start === nothing && break
        name_at = findnext("name=\"", xml, first(start))
        name_at === nothing && break
        name_from = last(name_at) + 1
        name_to = findnext('"', xml, name_from)
        name_to === nothing && break
        name = _xml_unescape(xml[name_from:(name_to - 1)])
        depth = 0
        i = first(start)
        stop = nothing
        while true
            open_at = findnext("<source", xml, i)
            close_at = findnext("</source>", xml, i)
            close_at === nothing && break
            opens_source = open_at !== nothing &&
                first(open_at) < first(close_at) &&
                (
                startswith(SubString(xml, first(open_at)), "<source ") ||
                    startswith(SubString(xml, first(open_at)), "<source>")
            )
            if opens_source
                depth += 1
                i = last(open_at) + 1
            else
                depth -= 1
                i = last(close_at) + 1
                if depth == 0
                    stop = last(close_at)
                    break
                end
            end
        end
        stop === nothing && break
        body = xml[first(start):stop]
        push!(
            fragments,
            (name, "<?xml version=\"1.0\"?>\n<sources>\n" * body * "\n</sources>\n"),
        )
        pos = stop + 1
    end
    return fragments
end

function _parse_file_batch(files::Vector{String}, language::String)
    results = Vector{ParseResult}(undef, length(files))
    tmp = mktempdir()
    try
        listed = String[]
        indexes = Int[]
        for (i, path) in pairs(files)
            readable = try
                open(path, "r") do io
                end
                true
            catch
                false
            end
            if !readable
                @warn "Could not read $path"
                results[i] = ParseResult(path, "", true)
                continue
            end
            batch_path = path
            if !_xml_safe_path(path)
                batch_path = joinpath(tmp, string(i, ".src"))
                cp(path, batch_path; force = true)
            end
            push!(listed, batch_path)
            push!(indexes, i)
        end
        if !isempty(listed)
            listfile = joinpath(tmp, "paths.txt")
            open(listfile, "w") do io
                for path in listed
                    println(io, path)
                end
            end
            xml, _ = _read_tree_sitter_xml(_make_parse_paths_cmd(listfile, language))
            by_name = Dict(name => fragment for (name, fragment) in _source_fragments(xml))
            for (batch_path, i) in zip(listed, indexes)
                fragment = get(by_name, batch_path, get(by_name, abspath(batch_path), ""))
                has_errors = isempty(fragment) || occursin("<ERROR", fragment)
                results[i] = ParseResult(files[i], fragment, has_errors)
            end
        end
        return results
    finally
        rm(tmp; recursive = true, force = true)
    end
end

# tree-sitter prints the XML document and, on syntax errors, a trailing summary
# line on stdout, then exits non-zero. Keep the document and drop the summary.
function _extract_tree_sitter_xml(raw::AbstractString)
    start_at = findfirst("<?xml", raw)
    start_at === nothing && return ""
    stop_at = findlast("</sources>", raw)
    stop_at === nothing && return ""
    return raw[first(start_at):last(stop_at)]
end

function _read_tree_sitter_xml(ts_cmd)
    io = IOBuffer()
    proc = run(pipeline(ignorestatus(ts_cmd), stdout = io))
    xml = _extract_tree_sitter_xml(String(take!(io)))
    has_errors = !success(proc) || occursin("<ERROR", xml)
    return isempty(xml) ? ("", true) : (xml, has_errors)
end

_enable_escape_chars(code) = begin
    # "\n", "\t" in input code are treated as escape chars and not strings
    for ch in ["\\n" => '\n', "\\t" => '\t', "\\r" => '\r']
        code = replace(code, ch[1] => ch[2])
    end
    return code
end

"""
    _parse(code::String, language::String; escape_chars=false, print_code=false)

The code parsing function for `::String` inputs. It is part of the internal API and should not be
used. Use `escape_chars=true` if the code contains explicitly the `\n`, `\t`
and `\r` characters. If `print_code` is `true` it will print the code.
"""
function _parse(code::String, language::String; escape_chars = false, print_code = false)
    check_language(language, _tree_sitter_language_names())
    escape_chars && (code = _enable_escape_chars(code))
    print_code && println("---\n$code\n---\n")

    return mktemp() do tmp_path, io
        write(io, code)
        flush(io)
        close(io)
        ts_cmd = _make_parse_file_cmd(tmp_path, language)  # reuse the existing file parser
        out, has_errors = try
            _read_tree_sitter_xml(ts_cmd)
        catch e
            @warn "Could not parse codei\n$e"
            "", true
        end
        return out, has_errors
    end
end

"""
    parse(code::Code, language::String; escape_chars=false, print_code=false)

Parsing function for `::Code` objects. Calls the `_parse` function for `::String`s.
Use `escape_chars=true` if the code contains explicitly the `\n`, `\t` and `\r`
characters. If `print_code` is `true` it will print the code.

"""
function Base.parse(code::Code, language::String; escape_chars = false, print_code = false)
    return ParseResult(nothing, _parse(code.code, language; escape_chars, print_code)...)
end

"""
    parse(code::File, language::String)

Parsing function for `::File` objects. Reads the content of the file, sends
it to tree-sitter for parsing and returns a `ParseResult` with  parse results.
"""
function Base.parse(file::File, language::String)
    check_language(language, _tree_sitter_language_names())
    _file = abspath(file.name)
    @debug "Parsing file @ $_file ..."
    # tree-sitter copies the path into <source name="..."> without escaping.
    # Read the file and parse a temporary copy so `&` or `"` in the path
    # cannot make the XML document unreadable.
    code = try
        read(_file, String)
    catch e
        @warn "Could not read $_file\n$e"
        return ParseResult(_file, "", true)
    end
    parsed, has_errors = _parse(code, language)
    return ParseResult(_file, parsed, has_errors)
end

"""
    parse(code::Directory, language::String)

Parsing function for `::Directory` objects. Reads the supported files in the
directory and parses them in one tree-sitter process.
"""
function Base.parse(dir::Directory, language::String)
    check_language(language, _tree_sitter_language_names())
    files = String[]
    for (root, _, names) in walkdir(dir.name)
        for name in names
            if any(
                    endswith(lowercase(name), lowercase(_ext))
                        for _ext in get(FILE_EXTENSIONS, language, [])
                )
                full_path = abspath(joinpath(root, name))
                if isvalid(String, read(full_path))
                    push!(files, abspath(joinpath(root, name)))
                else
                    @warn "File @$full_path is not a valid string; will not parse."
                end
            end
        end
    end
    return _parse_file_batch(files, language)
end

"""
    print_code_tree(code::String, language::String; maxdepth=100)

Prints the AST of a given piece of `code` written in a given
programming `language`.
"""
print_code_tree(code::String, language::String; maxdepth = 100) = begin
    print_tree(ParSitter.build_xml_tree(ParSitter.parse(ParSitter.Code(code), language).parsed).root; maxdepth)
end
