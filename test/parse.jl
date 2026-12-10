import ParSitter: LANGUAGES, parse, Code, Directory, File, ParseResult

test_dir = abspath(dirname(@__FILE__))

@testset "parser" begin
    for language in LANGUAGES
        @test ParSitter._make_parse_file_cmd("", language) isa Base.AbstractCmd
    end

    @test ParSitter._enable_escape_chars("\\na\\tb\\rc") == "\na\tb\rc"

    @testset "parsing of Directory & File" begin
        for language in LANGUAGES
            language_dir = joinpath(test_dir, "code", language)
            parsed = parse(Directory(language_dir), language)
            @test parsed isa Vector{ParseResult}   # parsing command executed and returned
            @test !isempty(parsed)  # contents were parsed
            for p in parsed
                @test p.file isa String
                @test !isempty(p.file)
                @test !isempty(p.parsed)
                @test !p.has_errors
            end
        end
    end

    @testset "parsing of String & Code" begin
        FILE_MAP = Dict(
            "python" => joinpath("test_project", "main.py"),
            "julia" => joinpath("test_project", "src", "cf1.jl"),
            "c" => joinpath("test_pass_value_lib", "test_pass_value.c"),
            "c_sharp" => "hello_world.cs",
            "r" => "r_snippet_lm.r"
        )
        for language in LANGUAGES
            language_dir = joinpath(test_dir, "code", language)
            file_path = joinpath(language_dir, FILE_MAP[language])
            # String
            parsed, has_errors = ParSitter._parse(
                read(file_path, String),
                language,
                escape_chars = false,
                print_code = false
            )
            @test parsed isa String         # parsing command executed and returned
            @test !isempty(parsed)          # contents were parsed
            @test !has_errors
            # Code
            parsed = parse(
                Code(read(file_path, String)),
                language,
                escape_chars = false,
                print_code = false
            )
            @test parsed isa ParseResult    # parsing command executed and returned
            @test isnothing(parsed.file)    # no file
            @test !isempty(parsed.parsed)   # contents were parsed
            @test !parsed.has_errors
        end
    end

    @testset "syntax errors keep the recovered tree" begin
        src = """
        def ok():
            return 1

        def (:
            return 2
        """
        parsed = parse(Code(src), "python")
        @test parsed.has_errors
        @test occursin("function_definition", parsed.parsed)
        @test occursin("<ERROR", parsed.parsed)
        doc = ParSitter.build_xml_tree(parsed)
        names = [n.name for n in AbstractTrees.PreOrderDFS(doc.root)]
        @test "function_definition" in names
        @test "ERROR" in names
    end

    @testset "multiline token text keeps newlines" begin
        src = "s = \"\"\"hello\nworld\"\"\"\n"
        parsed = parse(Code(src), "python")
        @test !parsed.has_errors
        @test occursin("hello\nworld", parsed.parsed)
        doc = ParSitter.build_xml_tree(parsed)
        contents = [
            n.content
                for n in AbstractTrees.PreOrderDFS(doc.root)
                if n.name == "string_content"
        ]
        @test any(c -> occursin("hello\nworld", c), contents)
    end

    @testset "file paths that are not valid XML attributes" begin
        # "a\"b.py" fails on Windows
        filenames = Sys.iswindows() ? ("a&b.py",) : ("a&b.py", "a\"b.py")
        dir = mktempdir()
        for name in filenames
            path = joinpath(dir, name)
            write(path, "x = 1\n")
            parsed = parse(File(path), "python")
            @test !parsed.has_errors
            @test parsed.file == abspath(path)
            @test !isempty(parsed.parsed)
            doc = ParSitter.build_xml_tree(parsed)
            @test doc.root.name == "sources"
        end
        rm(dir; recursive = true)
    end

    @testset "a directory is parsed in one pass" begin
        dir = mktempdir()
        write(joinpath(dir, "ok.py"), "s = \"\"\"hello\nworld\"\"\"\n")
        write(joinpath(dir, "bad.py"), "def (:\n    return 2\n")
        nested = joinpath(dir, "sub")
        mkdir(nested)
        write(joinpath(nested, "two.py"), "x = 1\n")
        unsafe = joinpath(dir, "a&b.py")
        write(unsafe, "y = 2\n")
        batch = parse(Directory(dir), "python")
        @test length(batch) == 4
        function signature(parsed)
            doc = ParSitter.build_xml_tree(parsed)
            return [
                (n.name, strip_space(n.content))
                    for n in AbstractTrees.PreOrderDFS(doc.root)
            ]
        end
        for parsed in batch
            alone = parse(File(parsed.file), "python")
            @test parsed.file == abspath(parsed.file)
            @test parsed.has_errors == alone.has_errors
            if parsed.has_errors
                @test occursin("<ERROR", parsed.parsed)
            else
                @test !isempty(parsed.parsed)
                @test signature(parsed) == signature(alone)
            end
        end
        @test count(p -> p.has_errors, batch) == 1
        @test any(p -> endswith(p.file, "a&b.py") && !p.has_errors, batch)
        rm(dir; recursive = true)
    end
    @testset "invalid file in directory" begin
        d = mktempdir()
        write(joinpath(d, "ok.py"), "x = 1\n")
        write(joinpath(d, "lat.py"), UInt8[0x23, 0xe9, 0x0a])    # "# é" in Latin-1
        P = ParSitter
        #@test_warn r"File [@,a-z,A-Z,0-9,/,_,\.]* is not a valid string; will not parse." P.parse(P.Directory(d), "python")
        rs = P.parse(P.Directory(d), "python")
        @test length(rs) == 1
    end
end
