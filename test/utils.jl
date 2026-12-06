@testset "utility functions" begin
    @testset "prune!" begin
        @testset "case 1" begin
            tt = build_tq_tree((1, 2, 3, (1, 2), 1, (4, (5, 1))))
            ParSitter.prune!(tt, 1)
            @test tt == build_tq_tree((1, 2, 3, (4, 5)))
        end

        @testset "case 1-string" begin
            tt = build_tq_tree((1, 2, 3, (1, 2), 1, (4, (5, 1))))
            ParSitter.prune!(tt, "1", nodevalue_function = n -> string(n.head))
            @test tt == build_tq_tree((1, 2, 3, (4, 5)))
        end

        @testset "case 2" begin
            tt = build_tq_tree((1, 2, 3, (1, 2), 1, (4, (5, 1))))
            ParSitter.prune!(tt, 2)
            @test tt == build_tq_tree((1, 3, 1, 1, (4, (5, 1))))
        end

        @testset "case 2-string" begin
            tt = build_tq_tree((1, 2, 3, (1, 2), 1, (4, (5, 1))))
            ParSitter.prune!(tt, "2", nodevalue_function = n -> string(n.head))
            @test tt == build_tq_tree((1, 3, 1, 1, (4, (5, 1))))
        end
    end

    @testset "utils: prune_from_root" begin
        # prune 1-node tree
        tt = build_tq_tree((1,))
        @test ParSitter.prune_from_root(tt, 1, 0, false) == ParSitter.prune_from_root(tt, 1, 0, true) == nothing

        # prune 2-node tree
        tt = build_tq_tree((1, 2))
        @test ParSitter.prune_from_root(tt, 1, 0, false) == ParSitter.prune_from_root(tt, 1, 0, true) == build_tq_tree((2,))

        # prune larger trees, quick_break = true
        tt = build_tq_tree((1, 2, (3, 4)))
        for nlevels in 1:3
            pt = ParSitter.prune_from_root(tt, nlevels, 0, true)  # no pruning, 1st level has > 1 child and quickbreak=true
            @test pt == tt
        end
        tt = build_tq_tree((1, (2, (3, 4, 5))))
        pt = ParSitter.prune_from_root(tt, 3, 0, true)  # prunes the first 2 levels, third has more than 1 child
        @test pt == build_tq_tree((3, 4, 5))

        # prune larger trees, quickbreak = false
        tt = build_tq_tree((1, (2, (3, 4, 5))))
        pt = ParSitter.prune_from_root(tt, 3, 0, false) # first 3 levels pruned
        @test pt == [build_tq_tree((4,)), build_tq_tree((5,))]
        pt = ParSitter.prune_from_root(tt, 5, 0, false) # whole tree pruned
        @test pt === nothing
    end
end
