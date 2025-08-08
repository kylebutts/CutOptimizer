"""
Abstract bin interface for 2D bin packing algorithms.

This module defines the abstract interface that all bin packing algorithms
must implement, providing a consistent API for different packing strategies.
"""

using ..CutOptimizer: UsedCutPiece, CutPieceWithId, StockPiece, ResultStockPiece
using Random

"""
Abstract base type for all bin packing algorithms.
"""
abstract type AbstractBin end

"""
Abstract type for bin packing heuristics.
"""
abstract type AbstractHeuristic end

"""
Interface that all bin implementations must provide.
"""

"""
Create a new bin instance.

# Arguments
- `BinType`: The concrete bin type to create
- `width`: Width of the stock piece
- `length`: Length of the stock piece  
- `blade_width`: Width of the cutting blade/kerf
- `pattern_direction`: Pattern direction of the stock piece
- `price`: Price of the stock piece

Returns a new bin instance.
"""
function new_bin end

"""
Calculate the fitness of this bin (0.0 to 1.0, higher is better).

# Arguments
- `bin`: The bin instance

Returns fitness value where 1.0 represents perfect packing with no waste.
"""
function fitness end

"""
Get the price of this bin.

# Arguments
- `bin`: The bin instance

Returns the price value.
"""
function price end

"""
Remove specified cut pieces from this bin.

# Arguments
- `bin`: The bin instance
- `cut_pieces`: Iterable of UsedCutPiece to remove

Returns the number of pieces actually removed.
"""
function remove_cut_pieces! end

"""
Get an iterator over the cut pieces in this bin.

# Arguments
- `bin`: The bin instance

Returns an iterator over UsedCutPiece instances.
"""
function cut_pieces end

"""
Get all possible heuristics for this bin type.

# Arguments
- `BinType`: The concrete bin type

Returns a vector of all possible heuristic configurations.
"""
function possible_heuristics end

"""
Insert a cut piece using a specific heuristic.

# Arguments
- `bin`: The bin instance
- `cut_piece`: The CutPieceWithId to insert
- `heuristic`: The heuristic configuration to use

Returns true if insertion succeeded, false otherwise.
"""
function insert_cut_piece_with_heuristic! end

"""
Insert a cut piece using a random heuristic.

# Arguments
- `bin`: The bin instance
- `cut_piece`: The CutPieceWithId to insert
- `rng`: Random number generator

Returns true if insertion succeeded, false otherwise.
"""
function insert_cut_piece_random_heuristic! end

"""
Check if this bin matches the given stock piece specification.

# Arguments
- `bin`: The bin instance
- `stock_piece`: The StockPiece to match against

Returns true if the bin represents this stock piece.
"""
function matches_stock_piece end

"""
Convert bin to final result representation.

# Arguments
- `bin`: The bin instance

Returns a ResultStockPiece for the final solution.
"""
function to_result_stock_piece end

# Default implementations for convenience

"""
Default implementation: insert with random heuristic by selecting randomly from possible heuristics.
"""
function insert_cut_piece_random_heuristic!(bin::AbstractBin, cut_piece::CutPieceWithId, rng::AbstractRNG)
    heuristics = possible_heuristics(typeof(bin))
    if isempty(heuristics)
        return false
    end
    heuristic = rand(rng, heuristics)
    return insert_cut_piece_with_heuristic!(bin, cut_piece, heuristic)
end

"""
Calculate area utilization fitness (simple default implementation).
"""
function area_fitness(used_area::Float64, total_area::Float64, penalty_factor::Float64 = 0.0)
    if total_area <= 0.0
        return 0.0
    end
    base_fitness = used_area / total_area
    # Apply penalty for fragmentation or other factors
    return max(0.0, min(1.0, base_fitness - penalty_factor))
end