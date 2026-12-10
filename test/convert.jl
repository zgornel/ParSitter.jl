@testset "Base.convert overloads" begin
    @testset "Iterable/Tuple -> TreeQueryExpr" begin
        TS = [(1,), (1, 2), (1, 2, (3, 4)), (1, 2, (3, (4, 5), (6, 7), 8))]
        for t in TS
            @test convert(
                ParSitter.TreeQueryExpr, t;   # force S-expression semantics through
                nodevalue = n -> n[1],            # nodevalue and children
                children = n -> AbstractTrees.children(n)[2:end]
            ) == build_tq_tree(t)
        end
    end
    @testset "TreeQueryExpr -> Tuple" begin
        # Vector of pair of tuples: they generate equivaluent TreeQueryExpr however,
        # the first form becomes the second when converting back to Tuple
        TTS = [
            (1,) => (1,),
            (1, 2, 3) => (1, 2, 3),
            (1, (2,)) => (1, (2,)),  # only child, keep (2,)
            (1, 2, (3,), 4, 5) => (1, 2, 3, 4, 5),
            ((1, 2), (3,), 4, 5, (6, (7, 8))) => ((1, 2), 3, 4, 5, (6, (7, (8,)))),
            (1, 2, (3, (4, 5, (6, -6, -6), 7, 5))) => (1, 2, (3, (4, 5, (6, -6, -6), 7, 5))),
        ]
        for (t, t2) in TTS
            # Convert Tuple to TreeQueryExpr and test for equal trees
            tq = ParSitter.build_tq_tree(t)
            tq2 = ParSitter.build_tq_tree(t2)
            @test tq == tq2
            # Convert back to Tuple and check against verification Tuples
            tt = convert(Tuple, tq)
            @test tt == t2
        end
    end

    @testset "Tuple -> TreeQueryExpr -> Tuple" begin
        TTS = [
            (1,) => ((1,), (1,)),
            (1, 2, 3) => ((1, 2, 3), 1, 2, 3),
            (1, (2,)) => ((1, (2,)), 1, ((2,), (2,))),
            (1, 2, (3,), 4, 5) => ((1, 2, (3,), 4, 5), 1, 2, ((3,), (3,)), 4, 5),
        ]
        for (t, t2) in TTS
            tt = convert(Tuple, convert(ParSitter.TreeQueryExpr, t))  # AbstractTrees semantics
            @test tt == t2
        end
    end

    @testset "TreeQueryExpr -> TreeQueryExpr" begin
        for q1 in [
                build_tq_tree((1, 2, "@x")),
                build_tq_tree((TreeQueryNode("1", nothing), TreeQueryNode("2", nothing), TreeQueryNode("@x", nothing))),
            ]
            q2 = convert(TreeQueryExpr, q1)
            @test q1 == q2
        end
    end

    @testset "TreeQueryExpr -> Any (should throw)" begin
        @test_throws MethodError TreeQueryExpr[1, "a"]
    end
end
