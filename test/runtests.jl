using Test
using CutOptimizer

@testset "CutOptimizer.jl" begin
	@testset "Basic Types" begin
		# Test PatternDirection
		@test rotated(None) == None
		@test rotated(ParallelToWidth) == ParallelToLength
		@test rotated(ParallelToLength) == ParallelToWidth

		# Test CutPiece construction
		cut_piece = CutPiece(width = 10, length = 20, quantity = 2)
		@test cut_piece.width == 10
		@test cut_piece.length == 20
		@test cut_piece.quantity == 2
		@test cut_piece.can_rotate == true

		# Test StockPiece construction
		stock_piece = StockPiece(width = 48, length = 96, price = 10)
		@test stock_piece.width == 48
		@test stock_piece.length == 96
		@test stock_piece.price == 10
	end

	@testset "Optimizer Interface" begin
		# Test Optimizer construction and basic operations
		optimizer = Optimizer()
		@test isempty(optimizer.stock_pieces)
		@test isempty(optimizer.cut_pieces)

		# Test adding stock pieces
		add_stock_piece!(optimizer, StockPiece(width = 48, length = 96, price = 10, quantity = 5))
		@test length(optimizer.stock_pieces) == 1
		@test optimizer.stock_pieces[1].width == 48

		# Test adding cut pieces
		add_cut_piece!(optimizer, CutPiece(width = 12, length = 24, quantity = 2))
		@test length(optimizer.cut_pieces) == 2  # quantity=2 creates 2 individual pieces
		@test optimizer.cut_pieces[1].width == 12

		# Test setting parameters
		set_cut_width!(optimizer, 3)
		@test optimizer.cut_width == 3

		set_random_seed!(optimizer, UInt64(42))
		@test optimizer.random_seed == UInt64(42)
	end

	@testset "Simple Optimization" begin
		# Test a simple optimization that should succeed
		optimizer = Optimizer()
		add_stock_piece!(optimizer, StockPiece(width = 100, length = 100, price = 10, quantity = 2))
		add_cut_piece!(optimizer, CutPiece(width = 25, length = 25, quantity = 4))

		# This should not throw an error
		@test_nowarn solution = optimize_guillotine(optimizer)

		solution = optimize_guillotine(optimizer)
		@test solution.fitness >= 0.0
		@test !isempty(solution.stock_pieces)

		# Test nested optimization as well
		@test_nowarn solution_nested = optimize_nested(optimizer)
	end

	@testset "Print Cut Breakdown" begin
		optimizer = Optimizer()
		add_stock_piece!(optimizer, StockPiece(width = 48, length = 96, price = 25, quantity = 1))
		add_cut_piece!(optimizer, CutPiece(width = 24, length = 24, quantity = 2, external_id = 1))
		add_cut_piece!(optimizer, CutPiece(width = 12, length = 36, quantity = 1, external_id = 2))
		
		solution = optimize_guillotine(optimizer)
		
		# Test that print function doesn't throw an error
		@test_nowarn print_cut_breakdown(solution, devnull)
		
		# Test with an empty solution
		empty_solution = Solution(fitness = 0.0, stock_pieces = ResultStockPiece[], price = 0)
		@test_nowarn print_cut_breakdown(empty_solution, devnull)
	end

	@testset "Plot Stock Piece" begin
		optimizer = Optimizer()
		add_stock_piece!(optimizer, StockPiece(width = 48, length = 96, price = 25, quantity = 1))
		add_cut_piece!(optimizer, CutPiece(width = 24, length = 24, quantity = 2, external_id = 1))
		add_cut_piece!(optimizer, CutPiece(width = 12, length = 36, quantity = 1, external_id = 2))
		
		solution = optimize_guillotine(optimizer)
		
		# Test that plot function doesn't throw an error
		@test_nowarn plot_stock_piece(solution, 1)
		
		# Test error handling for invalid stock index
		@test_throws ErrorException plot_stock_piece(solution, 10)
		@test_throws ErrorException plot_stock_piece(solution, 0)
		
		# Test with solution that has multiple stock pieces
		optimizer2 = Optimizer()
		add_stock_piece!(optimizer2, StockPiece(width = 24, length = 48, price = 15, quantity = 2))
		add_cut_piece!(optimizer2, CutPiece(width = 12, length = 12, quantity = 6, external_id = 1))
		
		solution2 = optimize_guillotine(optimizer2)
		if length(solution2.stock_pieces) > 1
			@test_nowarn plot_stock_piece(solution2, 2)
		end
		
		# Test combined plotting function
		@test_nowarn plot_all_stock_pieces(solution)
		@test_nowarn plot_all_stock_pieces(solution2)
		
		# Test with empty solution
		empty_solution = Solution(fitness = 0.0, stock_pieces = ResultStockPiece[], price = 0)
		@test_nowarn plot_all_stock_pieces(empty_solution)
	end

	@testset "Material System" begin
		# Test Material construction
		@testset "Material Types" begin
			material = Material(name="Plywood", cost_per_area=2.50)
			@test material.name == "Plywood"
			@test material.cost_per_area == 2.50
			@test isempty(material.properties)
			
			# Test Material equality
			material2 = Material(name="Plywood", cost_per_area=3.00)
			@test material == material2  # Should be equal based on name only
			
			# Test default material
			@test DEFAULT_MATERIAL.name == "default"
		end

		@testset "Basic Material Usage" begin
			optimizer = Optimizer()
			
			# Test adding stock pieces with materials
			add_stock_piece!(optimizer, 48, 96, 2; material="Plywood", price=25)
			add_stock_piece!(optimizer, 48, 96, 3; material="MDF", price=20)
			
			@test length(optimizer.stock_pieces) == 2
			@test optimizer.stock_pieces[1].material.name == "Plywood"
			@test optimizer.stock_pieces[2].material.name == "MDF"
			@test length(optimizer.materials) == 3  # default + Plywood + MDF
			
			# Test adding cut pieces with materials
			add_cut_piece!(optimizer, 24, 24, 2; material="Plywood", external_id=1)
			add_cut_piece!(optimizer, 12, 36, 1; material="MDF", external_id=2)
			
			@test length(optimizer.cut_pieces) == 3  # 2 + 1
			@test optimizer.cut_pieces[1].material.name == "Plywood"
			@test optimizer.cut_pieces[3].material.name == "MDF"
		end

		@testset "Material Validation" begin
			optimizer = Optimizer()
			
			# Add only Plywood stock
			add_stock_piece!(optimizer, 48, 96, 1; material="Plywood")
			
			# Should succeed with matching material
			@test_nowarn add_cut_piece!(optimizer, 24, 24, 1; material="Plywood")
			
			# Should fail with non-existent material
			@test_throws MaterialMismatchError add_cut_piece!(optimizer, 12, 12, 1; material="MDF")
		end

		@testset "Material Optimization" begin
			optimizer = Optimizer()
			
			# Add stock pieces of different materials
			add_stock_piece!(optimizer, 96, 48, 2; material="Plywood", price=25)
			add_stock_piece!(optimizer, 96, 48, 2; material="MDF", price=20)
			
			# Add cut pieces requiring specific materials
			add_cut_piece!(optimizer, 24, 24, 2; material="Plywood", external_id=1)
			add_cut_piece!(optimizer, 24, 24, 2; material="MDF", external_id=2)
			add_cut_piece!(optimizer, 12, 36, 1; material="Plywood", external_id=3)
			
			# Should optimize without errors
			solution = optimize_guillotine(optimizer)
			@test solution.fitness >= 0.0
			@test !isempty(solution.stock_pieces)
			
			# Verify materials are preserved in solution
			plywood_found = false
			mdf_found = false
			for stock_piece in solution.stock_pieces
				if stock_piece.material.name == "Plywood"
					plywood_found = true
					# Check that only Plywood cut pieces are on Plywood stock
					for cut_piece in stock_piece.cut_pieces
						@test cut_piece.material.name == "Plywood"
					end
				elseif stock_piece.material.name == "MDF"
					mdf_found = true
					# Check that only MDF cut pieces are on MDF stock
					for cut_piece in stock_piece.cut_pieces
						@test cut_piece.material.name == "MDF"
					end
				end
			end
			
			@test plywood_found || mdf_found  # At least one material should be used
		end

		@testset "Material Output Functions" begin
			optimizer = Optimizer()
			add_stock_piece!(optimizer, 48, 96, 1; material="Plywood", price=25)
			add_stock_piece!(optimizer, 48, 96, 1; material="MDF", price=20)
			add_cut_piece!(optimizer, 24, 24, 1; material="Plywood", external_id=1)
			add_cut_piece!(optimizer, 12, 36, 1; material="MDF", external_id=2)
			
			solution = optimize_guillotine(optimizer)
			
			# Test print function with materials
			@test_nowarn print_cut_breakdown(solution, devnull)
			
			# Test that material information appears in output
			io = IOBuffer()
			print_cut_breakdown(solution, io)
			output = String(take!(io))
			@test occursin("Plywood", output) || occursin("MDF", output)
		end

		@testset "Material Visualization" begin
			optimizer = Optimizer()
			add_stock_piece!(optimizer, 48, 96, 1; material="Plywood", price=25)
			add_stock_piece!(optimizer, 48, 96, 1; material="MDF", price=20)
			add_cut_piece!(optimizer, 24, 24, 1; material="Plywood", external_id=1)
			add_cut_piece!(optimizer, 12, 36, 1; material="MDF", external_id=2)
			
			solution = optimize_guillotine(optimizer)
			
			# Test visualization functions with materials
			@test_nowarn plot_stock_piece(solution, 1)
			@test_nowarn plot_all_stock_pieces(solution)
			
			# Test material color palette function
			@test_nowarn get_material_color_palette(solution)
			palette = get_material_color_palette(solution)
			@test isa(palette, Dict{String, Symbol})
		end

		@testset "Backward Compatibility" begin
			# Test that old code without materials still works
			optimizer = Optimizer()
			
			# Old style API should still work
			add_stock_piece!(optimizer, StockPiece(width = 48, length = 96, price = 25, quantity = 1))
			add_cut_piece!(optimizer, CutPiece(width = 24, length = 24, quantity = 2, external_id = 1))
			
			# Should use default material
			@test optimizer.stock_pieces[1].material.name == "default"
			@test optimizer.cut_pieces[1].material.name == "default"
			
			# Should optimize successfully
			@test_nowarn solution = optimize_guillotine(optimizer)
		end
		
		@testset "Decimal Dimensions" begin
			# Test decimal dimensions support
			optimizer = Optimizer()
			
			# Test adding stock pieces with decimal dimensions
			add_stock_piece!(optimizer, 96.5, 48.25, 2; material="Plywood", price=25)
			add_stock_piece!(optimizer, 48.75, 24.5, 1; material="MDF", price=20)
			
			# Test adding cut pieces with decimal dimensions
			add_cut_piece!(optimizer, 24.125, 18.5, 2; material="Plywood", external_id=1)
			add_cut_piece!(optimizer, 12.75, 8.25, 3; material="MDF", external_id=2)
			add_cut_piece!(optimizer, 6.5, 4.25, 1; material="Plywood", external_id=3)
			
			# Verify dimensions are preserved as Float64
			@test optimizer.stock_pieces[1].width == 96.5
			@test optimizer.stock_pieces[1].length == 48.25
			@test optimizer.stock_pieces[2].width == 48.75
			@test optimizer.stock_pieces[2].length == 24.5
			
			@test optimizer.cut_pieces[1].width == 24.125
			@test optimizer.cut_pieces[1].length == 18.5
			@test optimizer.cut_pieces[3].width == 12.75
			@test optimizer.cut_pieces[3].length == 8.25
			
			# Test optimization with decimal dimensions
			solution = optimize_guillotine(optimizer)
			@test solution.fitness > 0.0
			@test length(solution.stock_pieces) > 0
			
			# Verify decimal dimensions in solution
			@test isa(solution.stock_pieces[1].width, Float64)
			@test isa(solution.stock_pieces[1].length, Float64)
			@test solution.stock_pieces[1].width == 96.5
			@test solution.stock_pieces[1].length == 48.25
			
			# Test nested optimization with decimal dimensions
			optimizer2 = Optimizer()
			add_stock_piece!(optimizer2, 48.75, 24.125, 1; material="Oak")
			add_cut_piece!(optimizer2, 12.5, 6.25, 4; material="Oak")
			
			solution2 = optimize_nested(optimizer2)
			@test solution2.fitness > 0.0
			@test solution2.stock_pieces[1].width == 48.75
			@test solution2.stock_pieces[1].length == 24.125
		end
		
		@testset "Cut List Validation" begin
			# Test that optimization preserves exact cut list requirements
			optimizer = Optimizer()
			
			# Add stock pieces
			add_stock_piece!(optimizer, 96.0, 7.25, 2; material="Cherry", price=25)
			
			# Add cut pieces with specific quantities and external IDs for tracking
			add_cut_piece!(optimizer, 2.5, 66.0, 2; material="Cherry", external_id=100)
			add_cut_piece!(optimizer, 2.5, 68.625, 2; material="Cherry", external_id=200)
			add_cut_piece!(optimizer, 4.0, 15.0, 2; material="Cherry", external_id=300)
			add_cut_piece!(optimizer, 1.5, 24.0, 7; material="Cherry", external_id=400)
			
			# Verify total pieces requested
			@test length(optimizer.cut_pieces) == 13
			
			# Optimize
			solution = optimize_guillotine(optimizer)
			
			# Count pieces by external ID in solution
			id_counts = Dict{Int, Int}()
			total_pieces = 0
			for stock_piece in solution.stock_pieces
				for cut_piece in stock_piece.cut_pieces
					if cut_piece.external_id !== nothing
						id_counts[cut_piece.external_id] = get(id_counts, cut_piece.external_id, 0) + 1
						total_pieces += 1
					end
				end
			end
			
			# Verify exact quantities match request
			@test get(id_counts, 100, 0) == 2  # 2.5" × 66.0" pieces
			@test get(id_counts, 200, 0) == 2  # 2.5" × 68.625" pieces  
			@test get(id_counts, 300, 0) == 2  # 4.0" × 15.0" pieces
			@test get(id_counts, 400, 0) == 7  # 1.5" × 24.0" pieces
			@test total_pieces == 13           # Total pieces
			
			# Test with decimal dimensions too
			optimizer2 = Optimizer()
			add_stock_piece!(optimizer2, 48.5, 24.25, 1; material="Oak", price=20)
			add_cut_piece!(optimizer2, 12.25, 6.125, 3; material="Oak", external_id=500)
			add_cut_piece!(optimizer2, 8.5, 4.75, 2; material="Oak", external_id=600)
			
			solution2 = optimize_guillotine(optimizer2)
			
			# Count pieces in second solution
			id_counts2 = Dict{Int, Int}()
			total_pieces2 = 0
			for stock_piece in solution2.stock_pieces
				for cut_piece in stock_piece.cut_pieces
					if cut_piece.external_id !== nothing
						id_counts2[cut_piece.external_id] = get(id_counts2, cut_piece.external_id, 0) + 1
						total_pieces2 += 1
					end
				end
			end
			
			@test get(id_counts2, 500, 0) == 3  # 12.25" × 6.125" pieces
			@test get(id_counts2, 600, 0) == 2  # 8.5" × 4.75" pieces
			@test total_pieces2 == 5             # Total pieces
		end
	end
end
