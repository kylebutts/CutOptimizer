"""
Core data types for the CutOptimizer.jl package.

This module defines the fundamental data structures used throughout the optimizer,
including cut pieces, stock pieces, rectangles, and solution representations.
"""

using Parameters
using StaticArrays

"""
A material type for stock and cut pieces.

# Fields
- `name`: Name/identifier of the material
- `cost_per_area`: Cost per unit area (optional, for cost optimization)
- `properties`: Additional material properties (flexible dictionary)
"""
@with_kw struct Material
	name::String
	cost_per_area::Float64 = 0.0
	properties::Dict{String, Any} = Dict{String, Any}()
end

Base.:(==)(a::Material, b::Material) = a.name == b.name
Base.hash(material::Material, h::UInt) = hash(material.name, h)

"""
Default material constant for backward compatibility.
"""
const DEFAULT_MATERIAL = Material(name = "default")

"""
Indicates the linear direction of a pattern, grain, etc.
"""
@enum PatternDirection begin
	None = 1
	ParallelToWidth = 2
	ParallelToLength = 3
end

"""
Returns the opposite orientation of this `PatternDirection`.
"""
function rotated(direction::PatternDirection)
	if direction == None
		return None
	elseif direction == ParallelToWidth
		return ParallelToLength
	else  # ParallelToLength
		return ParallelToWidth
	end
end

"""
A rectangular piece that needs to be cut from a stock piece.

# Fields
- `quantity`: Number of this cut piece needed
- `external_id`: Optional ID for matching results with input
- `width`: Width of the rectangular cut piece
- `length`: Length of the rectangular cut piece
- `pattern_direction`: Pattern direction of this cut piece
- `can_rotate`: Whether optimizer can rotate this piece to fit
- `material`: Material this cut piece must be cut from
"""
@with_kw struct CutPiece
	quantity::Int
	external_id::Union{Int, Nothing} = nothing
	width::Float64
	length::Float64
	pattern_direction::PatternDirection = None
	can_rotate::Bool = true
	material::Material = DEFAULT_MATERIAL
end

"""
Internal representation of a cut piece with unique ID.
Used internally by the optimizer for tracking individual pieces.
"""
@with_kw struct CutPieceWithId
	id::Int
	external_id::Union{Int, Nothing} = nothing
	width::Float64
	length::Float64
	pattern_direction::PatternDirection = None
	can_rotate::Bool = true
	material::Material = DEFAULT_MATERIAL
end

"""
A rectangular stock piece available for cutting.

# Fields
- `width`: Width of the rectangular stock piece
- `length`: Length of the rectangular stock piece
- `pattern_direction`: Pattern direction of the stock piece
- `price`: Price per piece (for cost optimization)
- `quantity`: Available quantity (nothing means unlimited)
- `material`: Material type of this stock piece
"""
@with_kw struct StockPiece
	width::Float64
	length::Float64
	pattern_direction::PatternDirection = None
	price::Int = 0
	quantity::Union{Int, Nothing} = nothing
	material::Material = DEFAULT_MATERIAL
end

"""
A rectangle with position and dimensions.
"""
@with_kw struct Rect
	x::Float64 = 0.0
	y::Float64 = 0.0
	width::Float64 = 0.0
	length::Float64 = 0.0
end

"""
Enumeration of fit types for placing cut pieces in rectangles.
"""
@enum Fit begin
	FitNone = 1
	UprightExact = 2
	RotatedExact = 3
	Upright = 4
	Rotated = 5
end

is_none(fit::Fit) = fit == FitNone
is_upright(fit::Fit) = fit in (Upright, UprightExact)
is_rotated(fit::Fit) = fit in (Rotated, RotatedExact)

"""
Check if a cut piece fits within this rectangle given the pattern direction.

# Arguments
- `rect`: The rectangle to fit into
- `pattern_direction`: Pattern direction of the containing stock piece
- `cut_piece`: The cut piece to fit
- `prefer_rotated`: Whether to prefer rotated orientation when both fit

Returns the type of fit (or FitNone if no fit).
"""
function fit_cut_piece(rect::Rect, pattern_direction::PatternDirection,
	cut_piece::CutPieceWithId, prefer_rotated::Bool = false)

	# Check upright fit
	upright_fit = nothing
	if cut_piece.pattern_direction == pattern_direction
		if cut_piece.width == rect.width && cut_piece.length == rect.length
			upright_fit = UprightExact
		elseif cut_piece.width <= rect.width && cut_piece.length <= rect.length
			upright_fit = Upright
		end
	end

	# Check rotated fit
	rotated_fit = nothing
	if cut_piece.can_rotate && rotated(cut_piece.pattern_direction) == pattern_direction
		if cut_piece.length == rect.width && cut_piece.width == rect.length
			rotated_fit = RotatedExact
		elseif cut_piece.length <= rect.width && cut_piece.width <= rect.length
			rotated_fit = Rotated
		end
	end

	# Return best fit based on preference
	if upright_fit !== nothing && rotated_fit !== nothing
		return prefer_rotated ? rotated_fit : upright_fit
	elseif upright_fit !== nothing
		return upright_fit
	elseif rotated_fit !== nothing
		return rotated_fit
	else
		return FitNone
	end
end

"""
Check if this rectangle contains another rectangle.
"""
function contains(outer::Rect, inner::Rect)
	return inner.x >= outer.x &&
		   inner.x + inner.width <= outer.x + outer.width &&
		   inner.y >= outer.y &&
		   inner.y + inner.length <= outer.y + outer.length
end

"""
Check if a stock piece can fit a cut piece.
"""
function fits_cut_piece(stock::StockPiece, cut_piece::CutPieceWithId)
	# Check material compatibility first
	if stock.material != cut_piece.material
		return false
	end

	rect = Rect(x = 0, y = 0, width = stock.width, length = stock.length)
	return fit_cut_piece(rect, stock.pattern_direction, cut_piece, false) != FitNone
end

"""
A cut piece that has been placed in a solution.
Used internally during optimization.
"""
@with_kw struct UsedCutPiece
	id::Int
	external_id::Union{Int, Nothing} = nothing
	rect::Rect
	pattern_direction::PatternDirection = None
	is_rotated::Bool = false
	can_rotate::Bool = true
	material::Material = DEFAULT_MATERIAL
end

"""
A cut piece in the final solution returned to the user.
"""
@with_kw struct ResultCutPiece
	external_id::Union{Int, Nothing} = nothing
	x::Float64
	y::Float64
	width::Float64
	length::Float64
	pattern_direction::PatternDirection = None
	is_rotated::Bool = false
	material::Material = DEFAULT_MATERIAL
end

"""
A stock piece used in the solution with its cut layout.
"""
@with_kw struct ResultStockPiece
	width::Float64
	length::Float64
	pattern_direction::PatternDirection = None
	cut_pieces::Vector{ResultCutPiece} = ResultCutPiece[]
	waste_pieces::Vector{Rect} = Rect[]
	price::Int = 0
	material::Material = DEFAULT_MATERIAL
end

"""
Complete optimization solution.
"""
@with_kw struct Solution
	fitness::Float64
	stock_pieces::Vector{ResultStockPiece} = ResultStockPiece[]
	price::Int = 0
end

"""
Errors that can occur during optimization.
"""
abstract type CutOptimizationError <: Exception end

struct NoFitError <: CutOptimizationError
	cut_piece::CutPiece
end

struct MaterialMismatchError <: CutOptimizationError
	cut_piece::CutPiece
	available_materials::Vector{String}
end

Base.showerror(io::IO, e::NoFitError) = print(io, "Optimization failed: unable to find valid packing solution. The cut piece shown is an example: $(e.cut_piece). Consider using optimize_guillotine() instead of optimize_nested() for better compatibility.")
Base.showerror(io::IO, e::MaterialMismatchError) = print(io, "Cut piece requires material '$(e.cut_piece.material.name)' but only available materials are: $(join(e.available_materials, ", "))")

# Conversion functions
"""
Convert UsedCutPiece to CutPieceWithId (for algorithm operations).
"""
function to_cut_piece_with_id(used::UsedCutPiece)
	width, length, pattern_direction = if used.is_rotated
		used.rect.length, used.rect.width, rotated(used.pattern_direction)
	else
		used.rect.width, used.rect.length, used.pattern_direction
	end

	return CutPieceWithId(
		id = used.id,
		external_id = used.external_id,
		width = width,
		length = length,
		pattern_direction = pattern_direction,
		can_rotate = used.can_rotate,
		material = used.material,
	)
end

"""
Convert UsedCutPiece to ResultCutPiece (for final solution).
"""
function to_result_cut_piece(used::UsedCutPiece)
	return ResultCutPiece(
		external_id = used.external_id,
		x = used.rect.x,
		y = used.rect.y,
		width = used.rect.width,
		length = used.rect.length,
		pattern_direction = used.pattern_direction,
		is_rotated = used.is_rotated,
		material = used.material,
	)
end

"""
Convert Rect to ResultCutPiece.
"""
function to_result_cut_piece(rect::Rect)
	return ResultCutPiece(
		x = rect.x,
		y = rect.y,
		width = rect.width,
		length = rect.length,
	)
end

# Equality for UsedCutPiece (based on ID only)
Base.:(==)(a::UsedCutPiece, b::UsedCutPiece) = a.id == b.id
Base.hash(used::UsedCutPiece, h::UInt) = hash(used.id, h)
