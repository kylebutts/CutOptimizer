"""
Main optimizer implementation using Evolutionary.jl for genetic algorithm optimization.

This module provides the high-level interface for optimizing cut piece layouts
using either guillotine or nested cutting strategies.
"""

using .Bins: GuillotineBin, MaxRectsBin
using Random
using Plots

# Helper function to call the appropriate function based on bin type
function new_bin(::Type{GuillotineBin}, width::Float64, length::Float64, blade_width::Float64,
	pattern_direction::PatternDirection, price::Int, material::Material = DEFAULT_MATERIAL)
	return Bins.Guillotine.new_bin(GuillotineBin, width, length, blade_width, pattern_direction, price, material)
end

function new_bin(::Type{MaxRectsBin}, width::Float64, length::Float64, blade_width::Float64,
	pattern_direction::PatternDirection, price::Int, material::Material = DEFAULT_MATERIAL)
	return Bins.MaxRects.new_bin(MaxRectsBin, width, length, blade_width, pattern_direction, price, material)
end

function fitness(bin::GuillotineBin)
	return Bins.Guillotine.fitness(bin)
end

function fitness(bin::MaxRectsBin)
	return Bins.MaxRects.fitness(bin)
end

function price(bin::GuillotineBin)
	return Bins.Guillotine.price(bin)
end

function price(bin::MaxRectsBin)
	return Bins.MaxRects.price(bin)
end

function matches_stock_piece(bin::GuillotineBin, stock_piece::StockPiece)
	return Bins.Guillotine.matches_stock_piece(bin, stock_piece)
end

function matches_stock_piece(bin::MaxRectsBin, stock_piece::StockPiece)
	return Bins.MaxRects.matches_stock_piece(bin, stock_piece)
end

function insert_cut_piece_with_heuristic!(bin::GuillotineBin, cut_piece, heuristic)
	return Bins.Guillotine.insert_cut_piece_with_heuristic!(bin, cut_piece, heuristic)
end

function insert_cut_piece_with_heuristic!(bin::MaxRectsBin, cut_piece, heuristic)
	return Bins.MaxRects.insert_cut_piece_with_heuristic!(bin, cut_piece, heuristic)
end

function insert_cut_piece_random_heuristic!(bin::GuillotineBin, cut_piece, rng)
	return Bins.Guillotine.insert_cut_piece_random_heuristic!(bin, cut_piece, rng)
end

function insert_cut_piece_random_heuristic!(bin::MaxRectsBin, cut_piece, rng)
	return Bins.MaxRects.insert_cut_piece_random_heuristic!(bin, cut_piece, rng)
end

function remove_cut_pieces!(bin::GuillotineBin, cut_piece_ids)
	return Bins.Guillotine.remove_cut_pieces!(bin, cut_piece_ids)
end

function remove_cut_pieces!(bin::MaxRectsBin, cut_piece_ids)
	return Bins.MaxRects.remove_cut_pieces!(bin, cut_piece_ids)
end

function cut_pieces(bin::GuillotineBin)
	return Bins.Guillotine.cut_pieces(bin)
end

function cut_pieces(bin::MaxRectsBin)
	return Bins.MaxRects.cut_pieces(bin)
end

function to_result_stock_piece(bin::GuillotineBin)
	return Bins.Guillotine.to_result_stock_piece(bin)
end

function to_result_stock_piece(bin::MaxRectsBin)
	return Bins.MaxRects.to_result_stock_piece(bin)
end

"""
Get color palette for materials.
Assigns consistent colors to different materials across all visualizations.
"""
function get_material_color_palette(solution::Solution)
	# Collect all unique materials
	materials = Set{String}()
	for stock_piece in solution.stock_pieces
		push!(materials, stock_piece.material.name)
		for cut_piece in stock_piece.cut_pieces
			push!(materials, cut_piece.material.name)
		end
	end

	# Base color palette for materials
	material_colors = [:lightblue, :lightgreen, :lightcoral, :lightyellow, :lightpink,
		:lightcyan, :lightgoldenrod, :lavender, :lightseagreen, :lightsalmon,
		:lightsteelblue, :lightkhaki, :lightgray, :lightslategray, :lightblue]

	# Assign colors to materials
	material_palette = Dict{String, Symbol}()
	for (i, material) in enumerate(sort(collect(materials)))
		material_palette[material] = material_colors[mod(i-1, length(material_colors))+1]
	end

	return material_palette
end

"""
Print a detailed breakdown of the cutting solution.

Shows each stock piece and what cut pieces will be produced from it.

# Arguments
- `solution::Solution`: The optimization solution to print
- `io::IO = stdout`: Output stream (defaults to stdout)

# Example
```julia
result = optimize_guillotine(optimizer)
print_cut_breakdown(result)
```
"""
function print_cut_breakdown(solution::Solution, io::IO = stdout)
	println(io, "Cut Optimization Solution")
	println(io, "=" ^ 40)
	println(io, "Overall fitness: $(round(solution.fitness, digits=3))")
	println(io, "Total price: \$$(solution.price)")
	println(io)

	if isempty(solution.stock_pieces)
		println(io, "No stock pieces used.")
		return
	end

	for (i, stock_piece) in enumerate(solution.stock_pieces)
		# Format stock piece header
		material_str = stock_piece.material.name != "default" ? " [$(stock_piece.material.name)]" : ""
		println(io, "Stock Piece #$i:")
		println(io, "  $(stock_piece.width)\" × $(stock_piece.length)\" stock (\$$(stock_piece.price))$material_str")

		if isempty(stock_piece.cut_pieces)
			println(io, "  (No cut pieces)")
		else
			println(io, "  Cut pieces:")

			# Group cut pieces by dimensions to show quantities
			piece_counts = Dict{Tuple{Float64, Float64, Bool}, Int}()
			piece_info = Dict{Tuple{Float64, Float64, Bool}, Union{Int, Nothing}}()

			for cut_piece in stock_piece.cut_pieces
				key = (cut_piece.width, cut_piece.length, cut_piece.is_rotated)
				piece_counts[key] = get(piece_counts, key, 0) + 1
				if cut_piece.external_id !== nothing
					piece_info[key] = cut_piece.external_id
				end
			end

			# Sort by area (largest first)
			sorted_pieces = sort(collect(piece_counts),
				by = x -> x[1][1] * x[1][2], rev = true)

			for ((width, length, is_rotated), count) in sorted_pieces
				quantity_str = count > 1 ? " (×$count)" : ""
				rotation_str = is_rotated ? " [rotated]" : ""
				external_id = get(piece_info, (width, length, is_rotated), nothing)
				id_str = external_id !== nothing ? " [ID: $external_id]" : ""

				println(io, "    - $(width)\" × $(length)\"$rotation_str$quantity_str$id_str")
			end
		end

		# Show waste information if available
		if !isempty(stock_piece.waste_pieces)
			total_waste_area = sum(w.width * w.length for w in stock_piece.waste_pieces)
			stock_area = stock_piece.width * stock_piece.length
			waste_percentage = round(100 * total_waste_area / stock_area, digits = 1)
			println(io, "  Waste: $(total_waste_area) sq\" ($(waste_percentage)%)")
		end

		println(io)
	end

	# Summary statistics
	total_stock_area = sum(sp.width * sp.length for sp in solution.stock_pieces)
	total_cut_area = sum(sp -> sum(cp.width * cp.length for cp in sp.cut_pieces),
		solution.stock_pieces)
	total_waste_area = total_stock_area - total_cut_area
	efficiency = round(100 * total_cut_area / total_stock_area, digits = 1)

	println(io, "Summary:")
	println(io, "  Stock pieces used: $(length(solution.stock_pieces))")
	println(io, "  Total cut pieces: $(sum(length(sp.cut_pieces) for sp in solution.stock_pieces))")

	# Material breakdown
	material_counts = Dict{String, Int}()
	for stock_piece in solution.stock_pieces
		material_name = stock_piece.material.name
		material_counts[material_name] = get(material_counts, material_name, 0) + 1
	end

	if length(material_counts) > 1 || !haskey(material_counts, "default")
		println(io, "  Materials used:")
		for (material, count) in sort(collect(material_counts))
			println(io, "    - $material: $count stock piece$(count == 1 ? "" : "s")")
		end
	end

	println(io, "  Material efficiency: $(efficiency)%")
	println(io, "  Total waste: $(total_waste_area) sq\"")
end

"""
Plot a visual representation of a stock piece with its cut layout.

Shows the stock piece as a rectangle with all cut pieces positioned and colored.
Each cut piece is labeled with its dimensions and external ID if available.

# Arguments
- `solution::Solution`: The optimization solution containing the stock pieces
- `stock_index::Int`: Index of the stock piece to plot (1-based)
- `kwargs...`: Additional keyword arguments passed to Plots.jl

# Returns
- A Plots.jl plot object

# Example
```julia
result = optimize_guillotine(optimizer)
plot_stock_piece(result, 1)  # Plot the first stock piece
```
"""
function plot_stock_piece(solution::Solution, stock_index::Int; kwargs...)
	if stock_index < 1 || stock_index > length(solution.stock_pieces)
		error("Stock index $stock_index is out of range. Available indices: 1-$(length(solution.stock_pieces))")
	end

	stock_piece = solution.stock_pieces[stock_index]

	# Create material info for title
	material_str = stock_piece.material.name != "default" ? " [$(stock_piece.material.name)]" : ""

	# Create the plot with stock piece outline
	p = plot(
		xlims = (0, stock_piece.width),
		ylims = (0, stock_piece.length),
		aspect_ratio = :equal,
		grid = true,
		gridwidth = 1,
		gridcolor = :lightgray,
		title = "Stock Piece #$stock_index: $(stock_piece.width)\" × $(stock_piece.length)\" (\$$(stock_piece.price))$material_str",
		xlabel = "Width (inches)",
		ylabel = "Length (inches)",
		legend = :outertopright,
		background_color = :white;
		kwargs...,
	)

	# Draw stock piece outline
	plot!(p, [0, stock_piece.width, stock_piece.width, 0, 0],
		[0, 0, stock_piece.length, stock_piece.length, 0],
		linecolor = :black, linewidth = 3, label = "Stock boundary")

	# Color palette for different cut pieces
	colors = [:lightblue, :lightgreen, :lightcoral, :lightyellow, :lightpink,
		:lightcyan, :lightgoldenrod, :lavender, :lightseagreen, :lightsalmon,
		:lightsteelblue, :lightkhaki, :lightgray, :lightslategray, :lightblue]

	# Get material color palette for the solution
	material_palette = get_material_color_palette(solution)

	# Check if we have multiple materials to decide coloring strategy
	materials_in_stock = Set(cp.material.name for cp in stock_piece.cut_pieces)
	use_material_colors = length(materials_in_stock) > 1 || !("default" in materials_in_stock)

	# Track used external IDs to assign consistent colors
	external_id_colors = Dict{Union{Int, Nothing}, Symbol}()
	color_index = 1

	# Draw each cut piece
	for (i, cut_piece) in enumerate(stock_piece.cut_pieces)
		# Assign color based on material preference or external ID
		if use_material_colors
			color = material_palette[cut_piece.material.name]
		else
			# Assign color based on external ID for consistency
			if !haskey(external_id_colors, cut_piece.external_id)
				external_id_colors[cut_piece.external_id] = colors[mod(color_index-1, length(colors))+1]
				color_index += 1
			end
			color = external_id_colors[cut_piece.external_id]
		end

		# Calculate corner coordinates
		x1, y1 = cut_piece.x, cut_piece.y
		x2, y2 = x1 + cut_piece.width, y1 + cut_piece.length

		# Draw the cut piece rectangle
		plot!(p, [x1, x2, x2, x1, x1], [y1, y1, y2, y2, y1],
			fillcolor = color, fillalpha = 0.7,
			linecolor = :black, linewidth = 1,
			label = "")

		# Add text label with dimensions and ID
		center_x = x1 + cut_piece.width / 2
		center_y = y1 + cut_piece.length / 2

		# Create label text
		dimension_text = "$(cut_piece.width)\"×$(cut_piece.length)\""
		rotation_text = cut_piece.is_rotated ? " (R)" : ""
		material_text = cut_piece.material.name != "default" ? "\n[$(cut_piece.material.name)]" : ""
		id_text = cut_piece.external_id !== nothing ? "\nID: $(cut_piece.external_id)" : ""
		label_text = dimension_text * rotation_text * material_text * id_text

		# Add the label
		annotate!(p, center_x, center_y, text(label_text, :center, 8, :black))
	end

	# Draw waste areas if they exist
	if !isempty(stock_piece.waste_pieces)
		for (waste_idx, waste) in enumerate(stock_piece.waste_pieces)
			x1, y1 = waste.x, waste.y
			x2, y2 = x1 + waste.width, y1 + waste.length

			# Draw waste area with hatching pattern (using diagonal lines)
			plot!(p, [x1, x2, x2, x1, x1], [y1, y1, y2, y2, y1],
				fillcolor = :white, fillalpha = 0.3,
				linecolor = :red, linewidth = 1, linestyle = :dash,
				label = waste_idx == 1 ? "Waste" : "")

			# Add waste label
			center_x = x1 + waste.width / 2
			center_y = y1 + waste.length / 2
			annotate!(p, center_x, center_y, text("WASTE\n$(waste.width)\"×$(waste.length)\"",
				:center, 7, :red))
		end
	end

	# Add summary information as subtitle
	total_cut_area = sum(cp.width * cp.length for cp in stock_piece.cut_pieces)
	stock_area = stock_piece.width * stock_piece.length
	efficiency = round(100 * total_cut_area / stock_area, digits = 1)

	plot!(p, title = "Stock Piece #$stock_index: $(stock_piece.width)\" × $(stock_piece.length)\" (\$$(stock_piece.price))$material_str\n" *
					 "$(length(stock_piece.cut_pieces)) cut pieces, $(efficiency)% efficiency")

	return p
end

"""
Plot all stock pieces in a solution as subplots.

Creates a grid of plots showing the cut layout for each stock piece.

# Arguments
- `solution::Solution`: The optimization solution containing the stock pieces
- `kwargs...`: Additional keyword arguments passed to Plots.jl

# Returns
- A Plots.jl plot object with subplots

# Example
```julia
result = optimize_guillotine(optimizer)
plot_all_stock_pieces(result)
```
"""
function plot_all_stock_pieces(solution::Solution; kwargs...)
	n_stocks = length(solution.stock_pieces)

	if n_stocks == 0
		return plot(title = "No stock pieces to display", showaxis = false, grid = false)
	end

	# Calculate grid layout (prefer wider than tall)
	cols = ceil(Int, sqrt(n_stocks * 1.5))
	rows = ceil(Int, n_stocks / cols)

	plots = []
	for i in 1:n_stocks
		p = plot_stock_piece(solution, i, legend = false, title = "Stock #$i")
		push!(plots, p)
	end

	# Add empty plots if needed to fill the grid
	while length(plots) < rows * cols
		push!(plots, plot(showaxis = false, grid = false, title = ""))
	end

	return plot(plots..., layout = (rows, cols), size = (1200*cols, 800*rows); kwargs...)
end

"""
Individual representation for genetic algorithm optimization.
Encodes the solution as a sequence of cut pieces with associated heuristics.
"""
@with_kw struct OptimizationIndividual
	cut_sequence::Vector{Int}  # Order of cut pieces by ID
	heuristics::Vector  # Heuristic for each piece
end

# Define zero method for Evolutionary.jl compatibility (keeping for potential future use)
Base.zero(::Type{OptimizationIndividual}) = OptimizationIndividual(cut_sequence = Int[], heuristics = [])

"""
Convert integer back to heuristic tuple.
"""
function int_to_heuristic(index::Int, BinType::Type)
	heuristics = possible_heuristics(BinType)
	# Clamp index to valid range
	clamped_index = max(1, min(index, length(heuristics)))
	return heuristics[clamped_index]
end

"""
Tournament selection for genetic algorithm.
"""
function tournament_select(population::Vector{OptimizationIndividual},
	fitness_scores::Vector{Float64},
	tournament_size::Int,
	rng::AbstractRNG)
	indices = rand(rng, 1:length(population), tournament_size)
	tournament_fitness = fitness_scores[indices]
	winner_idx = indices[argmax(tournament_fitness)]
	return population[winner_idx]
end

"""
Crossover two optimization individuals using Order Crossover (OX) for permutation preservation.
"""
function crossover_individuals(parent1::OptimizationIndividual,
	parent2::OptimizationIndividual,
	rng::AbstractRNG)
	n = length(parent1.cut_sequence)

	# Handle edge case where sequence is too short for crossover
	if n <= 1
		# Return a copy of parent1 since crossover isn't meaningful
		new_sequence = copy(parent1.cut_sequence)
	else
		# Order Crossover (OX) - preserves permutation property
		# 1. Select a random segment from parent1
		start_pos = rand(rng, 1:n)
		end_pos = rand(rng, start_pos:n)

		# 2. Copy the segment from parent1
		new_sequence = fill(0, n)  # Use 0 as placeholder
		new_sequence[start_pos:end_pos] = parent1.cut_sequence[start_pos:end_pos]

		# 3. Fill remaining positions with parent2's sequence, maintaining order
		parent2_filtered = filter(x -> x ∉ parent1.cut_sequence[start_pos:end_pos], parent2.cut_sequence)

		j = 1
		for i in 1:n
			if new_sequence[i] == 0  # Placeholder position
				new_sequence[i] = parent2_filtered[j]
				j += 1
			end
		end
	end

	# Uniform crossover for heuristics
	new_heuristics = []
	for i in 1:length(parent1.heuristics)
		if rand(rng) < 0.5
			push!(new_heuristics, parent1.heuristics[i])
		else
			push!(new_heuristics, parent2.heuristics[i])
		end
	end

	return OptimizationIndividual(cut_sequence = new_sequence, heuristics = new_heuristics)
end

"""
Mutate an individual by changing some genes.
"""
function mutate_individual!(individual::OptimizationIndividual, BinType::Type, rng::AbstractRNG)
	# Mutate cut sequence by swapping two elements
	if length(individual.cut_sequence) > 1 && rand(rng) < 0.5
		i, j = rand(rng, 1:length(individual.cut_sequence), 2)
		individual.cut_sequence[i], individual.cut_sequence[j] =
			individual.cut_sequence[j], individual.cut_sequence[i]
	end

	# Mutate heuristics
	available_heuristics = possible_heuristics(BinType)
	for i in 1:length(individual.heuristics)
		if rand(rng) < 0.1  # 10% chance to mutate each heuristic
			individual.heuristics[i] = rand(rng, available_heuristics)
		end
	end
end

"""
Optimization problem definition containing all necessary data.
"""
@with_kw struct OptimizationProblem
	stock_pieces::Vector{StockPiece}
	cut_pieces::Vector{CutPieceWithId}
	blade_width::Float64
	allow_mixed_stock_sizes::Bool
end

"""
Main optimizer interface following the builder pattern from the Rust implementation.
"""
@with_kw mutable struct Optimizer
	stock_pieces::Vector{StockPiece} = StockPiece[]
	cut_pieces::Vector{CutPieceWithId} = CutPieceWithId[]
	cut_width::Float64 = 0
	random_seed::UInt64 = 1
	allow_mixed_stock_sizes::Bool = true
	next_cut_piece_id::Int = 1
	materials::Set{Material} = Set{Material}([DEFAULT_MATERIAL])
end

"""
Add a stock piece to the optimizer.
If the same stock piece is added multiple times, quantities are summed.
"""
function add_stock_piece!(optimizer::Optimizer, stock_piece::StockPiece)
	# Track the material
	push!(optimizer.materials, stock_piece.material)

	# Look for existing equivalent stock piece
	existing_idx = findfirst(optimizer.stock_pieces) do sp
		sp.width == stock_piece.width &&
			sp.length == stock_piece.length &&
			sp.pattern_direction == stock_piece.pattern_direction &&
			sp.price == stock_piece.price &&
			sp.material == stock_piece.material
	end

	if existing_idx !== nothing
		existing = optimizer.stock_pieces[existing_idx]
		if existing.quantity === nothing || stock_piece.quantity === nothing
			# If either has unlimited quantity, result is unlimited
			new_stock = StockPiece(
				width = existing.width,
				length = existing.length,
				pattern_direction = existing.pattern_direction,
				price = existing.price,
				quantity = nothing,
				material = existing.material,
			)
		else
			# Sum the quantities
			new_stock = StockPiece(
				width = existing.width,
				length = existing.length,
				pattern_direction = existing.pattern_direction,
				price = existing.price,
				quantity = existing.quantity + stock_piece.quantity,
				material = existing.material,
			)
		end
		optimizer.stock_pieces[existing_idx] = new_stock
	else
		push!(optimizer.stock_pieces, stock_piece)
	end

	return optimizer
end

"""
Add multiple stock pieces to the optimizer.
"""
function add_stock_pieces!(optimizer::Optimizer, stock_pieces)
	for stock_piece in stock_pieces
		add_stock_piece!(optimizer, stock_piece)
	end
	return optimizer
end

"""
Add a cut piece to the optimizer.
Automatically assigns unique IDs and expands quantities into individual pieces.
Validates that the requested material is available in stock.
"""
function add_cut_piece!(optimizer::Optimizer, cut_piece::CutPiece)
	# Validate that material is available in stock
	if cut_piece.material ∉ optimizer.materials
		available_materials = [m.name for m in optimizer.materials]
		throw(MaterialMismatchError(cut_piece, available_materials))
	end

	for _ in 1:cut_piece.quantity
		cut_piece_with_id = CutPieceWithId(
			id = optimizer.next_cut_piece_id,
			external_id = cut_piece.external_id,
			width = cut_piece.width,
			length = cut_piece.length,
			pattern_direction = cut_piece.pattern_direction,
			can_rotate = cut_piece.can_rotate,
			material = cut_piece.material,
		)
		push!(optimizer.cut_pieces, cut_piece_with_id)
		optimizer.next_cut_piece_id += 1
	end
	return optimizer
end

"""
Add multiple cut pieces to the optimizer.
"""
function add_cut_pieces!(optimizer::Optimizer, cut_pieces)
	for cut_piece in cut_pieces
		add_cut_piece!(optimizer, cut_piece)
	end
	return optimizer
end

"""
Set the cutting blade width (kerf thickness).
"""
function set_cut_width!(optimizer::Optimizer, cut_width::Int)
	optimizer.cut_width = cut_width
	return optimizer
end

"""
Set the random seed for reproducible results.
"""
function set_random_seed!(optimizer::Optimizer, seed::UInt64)
	optimizer.random_seed = seed
	return optimizer
end

"""
Set whether to allow mixed stock sizes in the solution.
"""
function allow_mixed_stock_sizes!(optimizer::Optimizer, allow::Bool)
	optimizer.allow_mixed_stock_sizes = allow
	return optimizer
end

"""
Convenience function: Add a stock piece with dimensions and optional material.

# Arguments
- `optimizer::Optimizer`: The optimizer instance
- `width::Real`: Width of the stock piece (accepts integers and decimals)
- `length::Real`: Length of the stock piece (accepts integers and decimals)
- `quantity::Int = 1`: Quantity of stock pieces (default: 1)
- `price::Int = 0`: Price per piece (default: 0)
- `pattern_direction::PatternDirection = None`: Pattern direction (default: None)
- `material::String = "default"`: Material name (default: "default")

# Examples
```julia
# Basic usage with integer dimensions
add_stock_piece!(optimizer, 96, 48)

# With decimal dimensions and material
add_stock_piece!(optimizer, 96.5, 48.25, 5; material="Plywood")

# With all parameters and decimal dimensions
add_stock_piece!(optimizer, 96.75, 48.5, 3; price=25, material="MDF", pattern_direction=ParallelToWidth)
```"""
function add_stock_piece!(optimizer::Optimizer, width::Real, length::Real, quantity::Int = 1;
	price::Int = 0,
	pattern_direction::PatternDirection = None,
	material::String = "default")
	material_obj = Material(name = material)
	stock_piece = StockPiece(
		width = Float64(width),
		length = Float64(length),
		quantity = quantity,
		price = price,
		pattern_direction = pattern_direction,
		material = material_obj,
	)
	return add_stock_piece!(optimizer, stock_piece)
end

"""
Convenience function: Add a cut piece with dimensions and optional material.

# Arguments
- `optimizer::Optimizer`: The optimizer instance
- `width::Real`: Width of the cut piece (accepts integers and decimals)
- `length::Real`: Length of the cut piece (accepts integers and decimals)
- `quantity::Int = 1`: Quantity of cut pieces (default: 1)
- `external_id::Union{Int, Nothing} = nothing`: External ID for tracking (default: nothing)
- `pattern_direction::PatternDirection = None`: Pattern direction (default: None)
- `can_rotate::Bool = true`: Whether piece can be rotated (default: true)
- `material::String = "default"`: Material name (default: "default")

# Examples
```julia
# Basic usage with integer dimensions
add_cut_piece!(optimizer, 24, 18)

# With decimal dimensions and material
add_cut_piece!(optimizer, 24.5, 18.25, 4; material="Plywood")

# With all parameters and decimal dimensions
add_cut_piece!(optimizer, 12.75, 8.5, 6; external_id=123, material="MDF", can_rotate=false)
```
"""
function add_cut_piece!(optimizer::Optimizer, width::Real, length::Real, quantity::Int = 1;
	external_id::Union{Int, Nothing} = nothing,
	pattern_direction::PatternDirection = None,
	can_rotate::Bool = true,
	material::String = "default")
	material_obj = Material(name = material)
	cut_piece = CutPiece(
		width = Float64(width),
		length = Float64(length),
		quantity = quantity,
		external_id = external_id,
		pattern_direction = pattern_direction,
		can_rotate = can_rotate,
		material = material_obj,
	)
	return add_cut_piece!(optimizer, cut_piece)
end

"""
Optimize using guillotine cuts (suitable for panel saws).
"""
function optimize_guillotine(optimizer::Optimizer; progress_callback = x -> nothing)
	return optimize_with_bin_type(GuillotineBin, optimizer, progress_callback)
end

"""
Optimize using nested cuts (suitable for CNC routers).
"""
function optimize_nested(optimizer::Optimizer; progress_callback = x -> nothing)
	return optimize_with_bin_type(MaxRectsBin, optimizer, progress_callback)
end

"""
Group stock and cut pieces by material for separate optimization.
Returns a dictionary mapping material names to (stock_pieces, cut_pieces) tuples.
"""
function group_by_material(optimizer::Optimizer)
	material_groups = Dict{String, Tuple{Vector{StockPiece}, Vector{CutPieceWithId}}}()

	# Group stock pieces by material
	stock_by_material = Dict{String, Vector{StockPiece}}()
	for stock_piece in optimizer.stock_pieces
		material_name = stock_piece.material.name
		if !haskey(stock_by_material, material_name)
			stock_by_material[material_name] = StockPiece[]
		end
		push!(stock_by_material[material_name], stock_piece)
	end

	# Group cut pieces by material
	cut_by_material = Dict{String, Vector{CutPieceWithId}}()
	for cut_piece in optimizer.cut_pieces
		material_name = cut_piece.material.name
		if !haskey(cut_by_material, material_name)
			cut_by_material[material_name] = CutPieceWithId[]
		end
		push!(cut_by_material[material_name], cut_piece)
	end

	# Combine into material groups (only include materials that have both stock and cuts)
	for material_name in keys(stock_by_material)
		if haskey(cut_by_material, material_name)
			material_groups[material_name] = (
				stock_by_material[material_name],
				cut_by_material[material_name],
			)
		end
	end

	return material_groups
end

"""
Internal optimization implementation for a specific bin type.
"""
function optimize_with_bin_type(BinType::Type, optimizer::Optimizer, progress_callback)
	if isempty(optimizer.cut_pieces)
		return Solution(fitness = 1.0, stock_pieces = ResultStockPiece[], price = 0)
	end

	# Group by material for separate optimization
	material_groups = group_by_material(optimizer)

	if isempty(material_groups)
		return Solution(fitness = 1.0, stock_pieces = ResultStockPiece[], price = 0)
	end

	# If only one material, use the existing optimization
	if length(material_groups) == 1
		material_name, (stock_pieces, cut_pieces) = first(material_groups)
		temp_optimizer = Optimizer(
			stock_pieces = stock_pieces,
			cut_pieces = cut_pieces,
			cut_width = optimizer.cut_width,
			random_seed = optimizer.random_seed,
			allow_mixed_stock_sizes = optimizer.allow_mixed_stock_sizes,
			next_cut_piece_id = optimizer.next_cut_piece_id,
			materials = optimizer.materials,
		)
		return optimize_with_bin_type_single_material(BinType, temp_optimizer, progress_callback)
	end

	# Multiple materials - optimize each separately and combine results
	all_stock_pieces = ResultStockPiece[]
	total_price = 0
	total_fitness = 0.0

	for (material_name, (stock_pieces, cut_pieces)) in material_groups
		# Create a temporary optimizer for this material
		temp_optimizer = Optimizer(
			stock_pieces = stock_pieces,
			cut_pieces = cut_pieces,
			cut_width = optimizer.cut_width,
			random_seed = optimizer.random_seed,
			allow_mixed_stock_sizes = optimizer.allow_mixed_stock_sizes,
			next_cut_piece_id = optimizer.next_cut_piece_id,
			materials = Set([first(stock_pieces).material]),  # Single material set
		)

		# Optimize this material
		material_solution = optimize_with_bin_type_single_material(BinType, temp_optimizer, progress_callback)

		# Add results to combined solution
		append!(all_stock_pieces, material_solution.stock_pieces)
		total_price += material_solution.price
		total_fitness += material_solution.fitness * length(cut_pieces)  # Weight by number of pieces
	end

	# Calculate weighted average fitness
	if !isempty(optimizer.cut_pieces)
		total_fitness /= length(optimizer.cut_pieces)
	end

	return Solution(
		fitness = total_fitness,
		stock_pieces = all_stock_pieces,
		price = total_price,
	)
end

"""
Single-material optimization implementation (original algorithm).
"""
function optimize_with_bin_type_single_material(BinType::Type, optimizer::Optimizer, progress_callback)
	if isempty(optimizer.cut_pieces)
		return Solution(fitness = 1.0, stock_pieces = ResultStockPiece[], price = 0)
	end

	# Get unique stock sizes for separate optimization
	size_groups = group_stock_by_size(optimizer.stock_pieces)

	num_runs = length(size_groups) + (optimizer.allow_mixed_stock_sizes ? 1 : 0)

	best_result = nothing

	# Try mixed sizes first if allowed
	if optimizer.allow_mixed_stock_sizes
		try
			result = optimize_with_stock_pieces(BinType, optimizer, optimizer.stock_pieces,
				x -> progress_callback(x / num_runs))
			best_result = result
		catch e
			if !(e isa NoFitError)
				rethrow(e)
			end
		end
	end

	# Try each stock size separately
	for (i, (size_key, stock_pieces)) in enumerate(size_groups)
		try
			completed_runs = optimizer.allow_mixed_stock_sizes ? 1 + i - 1 : i - 1
			result = optimize_with_stock_pieces(BinType, optimizer, stock_pieces,
				x -> progress_callback((completed_runs + x) / num_runs))

			if best_result === nothing || is_better_solution(result, best_result)
				best_result = result
			end
		catch e
			if !(e isa NoFitError)
				rethrow(e)
			end
		end
	end

	if best_result === nothing
		# No valid solution found
		throw(
			NoFitError(
				CutPiece(
					quantity = 1,
					external_id = optimizer.cut_pieces[1].external_id,
					width = optimizer.cut_pieces[1].width,
					length = optimizer.cut_pieces[1].length,
					pattern_direction = optimizer.cut_pieces[1].pattern_direction,
					can_rotate = optimizer.cut_pieces[1].can_rotate,
					material = optimizer.cut_pieces[1].material,
				),
			),
		)
	end

	# Sort stock pieces by size (largest first)
	sort!(best_result.stock_pieces, by = sp -> (sp.width, sp.length), rev = true)

	return best_result
end

"""
Optimize with a specific set of stock pieces.
"""
function optimize_with_stock_pieces(BinType::Type, optimizer::Optimizer, stock_pieces::Vector{StockPiece},
	progress_callback)
	problem = OptimizationProblem(
		stock_pieces = stock_pieces,
		cut_pieces = optimizer.cut_pieces,
		blade_width = optimizer.cut_width,
		allow_mixed_stock_sizes = optimizer.allow_mixed_stock_sizes,
	)

	# Generate initial population
	population_size = determine_population_size(optimizer.cut_pieces,
		length(possible_heuristics(BinType)))
	population = generate_initial_population(BinType, problem, population_size, optimizer.random_seed)

	# Set up genetic algorithm parameters
	rng = MersenneTwister(optimizer.random_seed)
	generations = 100
	elite_size = max(1, population_size ÷ 10)  # Keep top 10%
	tournament_size = 3
	mutation_rate = 0.1

	# Evolution loop
	for generation in 1:generations
		progress_callback(generation / generations)

		# Evaluate fitness for all individuals
		fitness_scores = [evaluate_individual(BinType, individual, problem) for individual in population]

		# Sort by fitness (higher is better)
		sorted_indices = sortperm(fitness_scores, rev = true)

		# Select elite individuals
		new_population = OptimizationIndividual[]
		for i in 1:elite_size
			push!(new_population, population[sorted_indices[i]])
		end

		# Generate offspring through tournament selection and reproduction
		while length(new_population) < population_size
			# Tournament selection
			parent1 = tournament_select(population, fitness_scores, tournament_size, rng)
			parent2 = tournament_select(population, fitness_scores, tournament_size, rng)

			# Crossover
			child = crossover_individuals(parent1, parent2, rng)

			# Mutation
			if rand(rng) < mutation_rate
				mutate_individual!(child, BinType, rng)
			end

			push!(new_population, child)
		end

		population = new_population
	end

	# Find and return best solution
	final_fitness = [evaluate_individual(BinType, individual, problem) for individual in population]
	best_index = argmax(final_fitness)
	best_individual = population[best_index]

	return decode_individual(BinType, best_individual, problem)
end

"""
Determine appropriate population size based on problem complexity.
"""
function determine_population_size(cut_pieces::Vector{CutPieceWithId}, num_heuristics::Int)
	num_cut_pieces = length(cut_pieces)
	if num_cut_pieces < 3
		return num_heuristics
	else
		denom = num_cut_pieces > 1 ? log10(num_cut_pieces) : 1.0
		unique_pieces = length(Set((cp.width, cp.length, cp.can_rotate, cp.pattern_direction)
								   for cp in cut_pieces))
		return max(num_heuristics * 3,
			Int(round(num_cut_pieces / denom + (unique_pieces - 1) * 10)))
	end
end

"""
Generate initial population using various heuristics.
"""
function generate_initial_population(BinType::Type, problem::OptimizationProblem,
	population_size::Int, random_seed::UInt64)
	rng = MersenneTwister(random_seed)
	population = OptimizationIndividual[]

	heuristics = possible_heuristics(BinType)

	# Sort cut pieces by size (largest first) for some individuals
	sorted_sequence = sortperm(problem.cut_pieces, by = cp -> (cp.width, cp.length), rev = true)

	# Create individuals with each heuristic and sorted sequence
	for heuristic in heuristics
		if length(population) >= population_size
			break
		end

		individual = OptimizationIndividual(
			cut_sequence = sorted_sequence,
			heuristics = fill(heuristic, length(problem.cut_pieces)),
		)
		push!(population, individual)
	end

	# Create individuals with each heuristic and random sequences
	if length(problem.cut_pieces) > 2
		for heuristic in heuristics
			if length(population) >= population_size
				break
			end

			shuffled_sequence = shuffle(rng, collect(1:length(problem.cut_pieces)))
			individual = OptimizationIndividual(
				cut_sequence = shuffled_sequence,
				heuristics = fill(heuristic, length(problem.cut_pieces)),
			)
			push!(population, individual)
		end

		# Fill remaining population with random individuals
		while length(population) < population_size
			random_sequence = shuffle(rng, collect(1:length(problem.cut_pieces)))
			random_heuristics = [rand(rng, heuristics) for _ in 1:length(problem.cut_pieces)]

			individual = OptimizationIndividual(
				cut_sequence = random_sequence,
				heuristics = random_heuristics,
			)
			push!(population, individual)
		end
	end

	return population
end

"""
Evaluate the fitness of an individual solution.
"""
function evaluate_individual(BinType::Type, individual::OptimizationIndividual,
	problem::OptimizationProblem)
	try
		solution = decode_individual(BinType, individual, problem)
		return solution.fitness
	catch e
		# Invalid solution gets very low fitness
		return -1.0
	end
end

"""
Decode an individual into an actual solution.
"""
function decode_individual(BinType::Type, individual::OptimizationIndividual,
	problem::OptimizationProblem)
	bins = BinType[]
	available_stock = copy(problem.stock_pieces)
	unused_pieces = Set{Int}()
	rng = MersenneTwister(1)  # Fixed seed for deterministic decoding

	# Try to place each cut piece in order
	for (i, piece_idx) in enumerate(individual.cut_sequence)
		cut_piece = problem.cut_pieces[piece_idx]
		heuristic = individual.heuristics[i]
		placed = false

		# Try existing bins first
		for bin in bins
			if insert_cut_piece_with_heuristic!(bin, cut_piece, heuristic)
				placed = true
				break
			end
		end

		# Create new bin if needed
		if !placed
			new_bin = create_new_bin(BinType, cut_piece, available_stock, problem, rng)
			if new_bin !== nothing
				if insert_cut_piece_with_heuristic!(new_bin, cut_piece, heuristic)
					push!(bins, new_bin)
					placed = true
				end
			end
		end

		if !placed
			push!(unused_pieces, piece_idx)
		end
	end

	# Calculate fitness and create solution
	if !isempty(unused_pieces)
		# Invalid solution due to unused pieces
		throw(NoFitError(CutPiece(quantity = 1, width = 10, length = 10)))
	end

	total_fitness = isempty(bins) ? 0.0 : sum(fitness(bin) for bin in bins) / length(bins)
	total_price = sum(price(bin) for bin in bins)

	result_stock_pieces = [to_result_stock_piece(bin) for bin in bins]

	return Solution(
		fitness = total_fitness,
		stock_pieces = result_stock_pieces,
		price = total_price,
	)
end

"""
Create a new bin from available stock pieces.
"""
function create_new_bin(BinType::Type, cut_piece::CutPieceWithId, available_stock::Vector{StockPiece},
	problem::OptimizationProblem, rng::AbstractRNG)
	# Find compatible stock pieces
	compatible_stock = filter(available_stock) do stock
		stock.quantity != 0 && fits_cut_piece(stock, cut_piece)
	end

	if isempty(compatible_stock)
		return nothing
	end

	# Select random compatible stock piece
	selected_stock = rand(rng, compatible_stock)

	# Decrement quantity
	stock_idx = findfirst(s -> s === selected_stock, available_stock)
	if selected_stock.quantity !== nothing
		available_stock[stock_idx] = StockPiece(
			width = selected_stock.width,
			length = selected_stock.length,
			pattern_direction = selected_stock.pattern_direction,
			price = selected_stock.price,
			quantity = selected_stock.quantity - 1,
			material = selected_stock.material,
		)
	end

	return new_bin(BinType, selected_stock.width, selected_stock.length,
		problem.blade_width, selected_stock.pattern_direction, selected_stock.price, selected_stock.material)
end

"""
Group stock pieces by size for separate optimization.
"""
function group_stock_by_size(stock_pieces::Vector{StockPiece})
	groups = Dict{Tuple{Float64, Float64}, Vector{StockPiece}}()

	for stock_piece in stock_pieces
		key = (stock_piece.width, stock_piece.length)
		if !haskey(groups, key)
			groups[key] = StockPiece[]
		end
		push!(groups[key], stock_piece)
	end

	return groups
end

"""
Compare two solutions to determine which is better.
"""
function is_better_solution(solution1::Solution, solution2::Solution)
	# Prefer solutions with positive fitness
	if solution1.fitness < 0.0 || solution2.fitness < 0.0
		return solution1.fitness > solution2.fitness
	end

	# Among valid solutions, prefer lower price, then higher fitness
	if solution1.price != solution2.price
		return solution1.price < solution2.price
	else
		return solution1.fitness > solution2.fitness
	end
end
