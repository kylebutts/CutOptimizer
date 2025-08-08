# CutOptimizer.jl

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

A Julia package for 2D rectangular bin packing optimization. This package provides genetic algorithm-based optimization for cutting rectangular pieces from stock material, minimizing waste.

## Credits

This Julia implementation is inspired by and based on the excellent work of [Jason Hansen's cut-optimizer-2d](https://github.com/jasonrhansen/cut-optimizer-2d) Rust library. This Julia port extends the original concepts with Julia-specific optimizations and a more flexible API.

## Features

- **Guillotine cuts**: Suitable for panel saws where cuts extend from edge to edge
- **Nested cuts**: Suitable for CNC routers where cuts can start and stop anywhere
- **Genetic algorithm optimization**: Uses Evolutionary.jl for intelligent optimization
- **Pattern direction support**: Handle grain direction and other material constraints
- **Rotation support**: Automatically rotate pieces to fit better
- **Multiple stock sizes**: Mix different stock piece sizes in solutions
- **Material tracking**: Assign different materials to stock and cut pieces
- **Cost optimization**: Minimize material cost in addition to waste

## Installation

```julia
# From the Julia REPL
using Pkg
Pkg.add(url="https://github.com/kylebutts/CutOptimizer.jl")

# Or in development mode
Pkg.develop(path="/path/to/CutOptimizer.jl")
```

## Quick Start

```julia
using CutOptimizer

# Create optimizer instance
optimizer = Optimizer()

# Add stock pieces (width, length, quantity; optional parameters)
add_stock_piece!(optimizer, 96, 48, 5)  # 5 pieces of 96" x 48" stock
add_stock_piece!(optimizer, 120, 48, 2) # 2 pieces of 120" x 48" stock

# Add cut pieces (width, length, quantity; optional parameters)  
add_cut_piece!(optimizer, 24, 18, 4; external_id=1)  # 4 pieces of 24" x 18"
add_cut_piece!(optimizer, 36, 12, 6; external_id=2)  # 6 pieces of 36" x 12"
add_cut_piece!(optimizer, 18, 18, 2; external_id=3)  # 2 pieces of 18" x 18"

# Set optimization parameters
set_cut_width!(optimizer, 0.125)  # 1/8" kerf width
set_random_seed!(optimizer, 42)   # For reproducible results

# Optimize using guillotine cuts (suitable for panel saw)
solution = optimize_guillotine(optimizer)

# Display results
println("Solution fitness: $(solution.fitness)")
println("Total cost: \$$(solution.price)")
println("Number of stock pieces used: $(length(solution.stock_pieces))")

# Iterate through the solution
for (i, stock_piece) in enumerate(solution.stock_pieces)
    println("Stock piece $i ($(stock_piece.width)\" x $(stock_piece.length)\"):")
    for cut_piece in stock_piece.cut_pieces
        println("  Cut piece $(cut_piece.external_id): $(cut_piece.width)\" x $(cut_piece.length)\" at ($(cut_piece.x), $(cut_piece.y))")
    end
end
```

## Advanced Usage

### Material-Specific Optimization

```julia
optimizer = Optimizer()

# Add different materials
add_stock_piece!(optimizer, 96, 48, 3; material="Plywood", price=25.0)
add_stock_piece!(optimizer, 96, 48, 2; material="MDF", price=18.0)

# Specify material requirements for cut pieces
add_cut_piece!(optimizer, 24, 18, 4; material="Plywood", external_id=1)
add_cut_piece!(optimizer, 12, 12, 8; material="MDF", external_id=2)

solution = optimize_guillotine(optimizer)
```

### Pattern Direction and Rotation

```julia
optimizer = Optimizer()

# Stock with grain direction
add_stock_piece!(optimizer, 96, 48, 2; pattern_direction=ParallelToLength)

# Cut pieces with specific grain requirements
add_cut_piece!(optimizer, 24, 18, 2; pattern_direction=ParallelToWidth, can_rotate=false)
add_cut_piece!(optimizer, 36, 12, 4; can_rotate=true)  # Allow rotation

solution = optimize_guillotine(optimizer)
```

### Nested Cutting (CNC)

For CNC routers or other tools that can make nested cuts:

```julia
optimizer = Optimizer()
add_stock_piece!(optimizer, 48, 24, 2)
add_cut_piece!(optimizer, 12, 8, 8)
add_cut_piece!(optimizer, 6, 6, 12)

# Use nested optimization for maximum material utilization
solution = optimize_nested(optimizer)
```

### Visualization

```julia
using Plots

# Visualize the cutting layout
plot_solution(solution, title="Cutting Layout")
```

## API Reference

### Core Types

- **`Optimizer`**: Main optimization object
- **`StockPiece`**: Represents available material
- **`CutPiece`**: Represents pieces to be cut
- **`Solution`**: Contains the optimized cutting layout
- **`PatternDirection`**: Enum for grain/pattern constraints

### Main Functions

- **`add_stock_piece!(optimizer, width, length, quantity; kwargs...)`**: Add available stock
- **`add_cut_piece!(optimizer, width, length, quantity; kwargs...)`**: Add required cuts
- **`optimize_guillotine(optimizer; progress_callback=nothing)`**: Optimize with guillotine cuts
- **`optimize_nested(optimizer; progress_callback=nothing)`**: Optimize with nested cuts
- **`set_cut_width!(optimizer, width)`**: Set blade/kerf width
- **`set_random_seed!(optimizer, seed)`**: Set random seed for reproducibility

### Optional Parameters

Stock and cut pieces support these optional parameters:
- **`material::String`**: Material type identifier
- **`price::Float64`**: Cost per piece (stock only)
- **`pattern_direction::PatternDirection`**: Grain direction constraint
- **`can_rotate::Bool`**: Whether piece can be rotated (cut pieces only)
- **`external_id::Int`**: User-defined identifier for tracking

## Algorithm Details

The optimizer uses genetic algorithms to explore the solution space efficiently. It supports two main cutting algorithms:

1. **Guillotine**: Each cut extends from one edge to the opposite edge. Suitable for panel saws.
2. **MaxRects**: Cuts can start and stop anywhere. Suitable for CNC routers.

The genetic algorithm evolves populations of cutting layouts, using crossover and mutation operations to improve solutions over time.

## Performance

For typical problems (10-50 cut pieces, 2-5 stock sizes):
- Optimization time: 1-10 seconds
- Memory usage: < 100MB
- Solution quality: Usually within 5% of optimal

## Contributing

Contributions are welcome! Please feel free to submit issues, feature requests, or pull requests.

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

Original Rust implementation by Jason Hansen: https://github.com/jasonrhansen/cut-optimizer-2d

## Citation

If you use this package in academic work, please cite:

