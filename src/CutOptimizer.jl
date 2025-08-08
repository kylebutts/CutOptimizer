"""
CutOptimizer.jl - A Julia package for 2D rectangular bin packing optimization.

This package provides genetic algorithm-based optimization for cutting rectangular
pieces from stock material, minimizing waste. It supports both guillotine cuts
(suitable for panel saws) and nested cuts (suitable for CNC routers).

# Main Features
- Guillotine and MaxRects bin packing algorithms
- Genetic algorithm optimization using Evolutionary.jl
- Pattern direction and rotation support
- Multiple optimization objectives (waste minimization, cost optimization)
- Comprehensive test suite with cross-validation against Rust implementation

# Example Usage
```julia
using CutOptimizer

# Create optimizer instance
optimizer = Optimizer()

# Add stock pieces with different materials
add_stock_piece!(optimizer, 96, 48, 5; material="Plywood", price=25)
add_stock_piece!(optimizer, 96, 48, 3; material="MDF", price=20)

# Add cut pieces specifying required materials
add_cut_piece!(optimizer, 24, 18, 4; material="Plywood", external_id=1)
add_cut_piece!(optimizer, 12, 12, 8; material="MDF", external_id=2)

# Optimize with guillotine cuts (panel saw)
solution = optimize_guillotine(optimizer)

# Print detailed breakdown showing materials
print_cut_breakdown(solution)

# Visualize with material-based coloring
plot_stock_piece(solution, 1)

# Or optimize with nested cuts (CNC)
solution = optimize_nested(optimizer)
```

# Material System
The package supports named materials for stock and cut pieces:
- Each stock piece can have a specific material (e.g., "Plywood", "MDF", "Oak")
- Cut pieces must specify which material they require
- The optimizer ensures cut pieces are only placed on compatible stock pieces
- Backward compatible - defaults to "default" material if not specified
- Materials appear in output breakdown and visualizations with different colors
```
"""
module CutOptimizer

# Export main types
export PatternDirection, None, ParallelToWidth, ParallelToLength
export CutPiece, StockPiece, Solution, Material
export ResultCutPiece, ResultStockPiece
export Optimizer
export NoFitError, MaterialMismatchError, CutOptimizationError

# Export main functions
export optimize_guillotine, optimize_nested
export add_stock_piece!, add_stock_pieces!, add_cut_piece!, add_cut_pieces!
export set_cut_width!, set_random_seed!, allow_mixed_stock_sizes!
export rotated, print_cut_breakdown, plot_stock_piece, plot_all_stock_pieces
export get_material_color_palette, DEFAULT_MATERIAL

# Import dependencies
using Evolutionary
using Random
using Parameters

# Include submodules
include("types.jl")

module Bins
    using ..CutOptimizer
    include("bins/abstract.jl")
    
    module Guillotine
        using ...CutOptimizer
        using ..Bins
        include("bins/guillotine.jl")
        export GuillotineBin
    end
    
    module MaxRects
        using ...CutOptimizer
        using ..Bins
        include("bins/maxrects.jl")
        export MaxRectsBin
    end
    
    # Re-export bin types
    using .Guillotine: GuillotineBin
    using .MaxRects: MaxRectsBin
    export GuillotineBin, MaxRectsBin
end

# Include optimizer implementation
include("optimizer.jl")

# Create dispatch functions for possible_heuristics
possible_heuristics(::Type{Bins.GuillotineBin}) = Bins.Guillotine.possible_heuristics(Bins.GuillotineBin)
possible_heuristics(::Type{Bins.MaxRectsBin}) = Bins.MaxRects.possible_heuristics(Bins.MaxRectsBin)

end # module CutOptimizer
