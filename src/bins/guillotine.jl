"""
Implementation of the Guillotine Algorithms for bin packing.

Based on "A Thousand Ways to Pack the Bin" by Jukka Jylänki.
This algorithm is suitable for guillotine cuts (like panel saws) where each cut
extends from one side to the other.
"""

using ..CutOptimizer: PatternDirection, CutPieceWithId, UsedCutPiece, StockPiece, 
                     ResultStockPiece, ResultCutPiece, Rect, Fit, FitNone, Upright, 
                     Rotated, UprightExact, RotatedExact, fit_cut_piece, 
                     to_result_cut_piece, is_none, is_upright, is_rotated, rotated
using ..Bins: AbstractBin, AbstractHeuristic, area_fitness
using Random
using Parameters

# Heuristics for selecting free rectangles
@enum FreeRectChoiceHeuristic begin
    BestAreaFit = 1
    BestShortSideFit = 2
    BestLongSideFit = 3
    WorstAreaFit = 4
    WorstShortSideFit = 5
    WorstLongSideFit = 6
    SmallestY = 7
end

# Heuristics for splitting free rectangles
@enum SplitHeuristic begin
    ShorterLeftoverAxis = 1
    LongerLeftoverAxis = 2
    MinimizeArea = 3
    MaximizeArea = 4
    ShorterAxis = 5
    LongerAxis = 6
end

# Heuristic for rotation preference
@enum RotateCutPieceHeuristic begin
    PreferUpright = 1
    PreferRotated = 2
end

# Combined heuristic type for GuillotineBin
const GuillotineHeuristic = Tuple{FreeRectChoiceHeuristic, SplitHeuristic, RotateCutPieceHeuristic}

@enum SplitAxis begin
    Horizontal = 1
    Vertical = 2
end

"""
Guillotine bin packing implementation.
Suitable for cutting operations that require guillotine cuts (panel saws).
"""
@with_kw mutable struct GuillotineBin <: AbstractBin
    width::Float64
    length::Float64
    blade_width::Float64
    pattern_direction::PatternDirection
    cut_pieces::Vector{UsedCutPiece} = UsedCutPiece[]
    free_rects::Vector{Rect} = [Rect(x=0.0, y=0.0, width=width, length=length)]
    price::Int = 0
    material::Material = DEFAULT_MATERIAL
end

# Implement abstract interface
function new_bin(::Type{GuillotineBin}, width::Float64, length::Float64, blade_width::Float64, 
                pattern_direction::PatternDirection, price::Int, material::Material = DEFAULT_MATERIAL)
    return GuillotineBin(
        width=width, 
        length=length, 
        blade_width=blade_width,
        pattern_direction=pattern_direction,
        price=price,
        material=material
    )
end

function fitness(bin::GuillotineBin)
    used_area = sum(p.rect.width * p.rect.length for p in bin.cut_pieces; init=0)
    free_area = sum(r.width * r.length for r in bin.free_rects; init=0)
    total_area = used_area + free_area
    
    if total_area == 0
        return 0.0
    end
    
    base_fitness = used_area / total_area
    # Penalty for fragmentation (more free rectangles = more fragmented)
    fragmentation_penalty = length(bin.free_rects) * 0.01
    return (base_fitness^(2.0 + fragmentation_penalty))
end

price(bin::GuillotineBin) = bin.price

function remove_cut_pieces!(bin::GuillotineBin, pieces_to_remove)
    old_len = length(bin.cut_pieces)
    
    # Remove pieces and add their rectangles back to free space
    for piece_to_remove in pieces_to_remove
        for i in length(bin.cut_pieces):-1:1
            if bin.cut_pieces[i] == piece_to_remove
                removed_piece = splice!(bin.cut_pieces, i)
                push!(bin.free_rects, removed_piece.rect)
            end
        end
    end
    
    # Merge adjacent free rectangles
    merge_free_rects!(bin)
    
    return old_len - length(bin.cut_pieces)
end

cut_pieces(bin::GuillotineBin) = bin.cut_pieces

function possible_heuristics(::Type{GuillotineBin})
    heuristics = GuillotineHeuristic[]
    
    for rect_choice in instances(FreeRectChoiceHeuristic)[1:3]  # Skip "worst" heuristics
        for split_method in instances(SplitHeuristic)
            for rotate_pref in instances(RotateCutPieceHeuristic)
                push!(heuristics, (rect_choice, split_method, rotate_pref))
            end
        end
    end
    
    return heuristics
end

function insert_cut_piece_with_heuristic!(bin::GuillotineBin, cut_piece::CutPieceWithId, 
                                        heuristic::GuillotineHeuristic)
    rect_choice, split_method, rotate_pref = heuristic
    prefer_rotated = (rotate_pref == PreferRotated)
    
    return insert_with_heuristics!(bin, cut_piece, true, rect_choice, split_method, prefer_rotated)
end

function insert_cut_piece_random_heuristic!(bin::GuillotineBin, cut_piece::CutPieceWithId, rng::AbstractRNG)
    heuristics = possible_heuristics(GuillotineBin)
    heuristic = rand(rng, heuristics)
    return insert_cut_piece_with_heuristic!(bin, cut_piece, heuristic)
end

function matches_stock_piece(bin::GuillotineBin, stock_piece::StockPiece)
    return bin.width == stock_piece.width &&
           bin.length == stock_piece.length &&
           bin.pattern_direction == stock_piece.pattern_direction &&
           bin.price == stock_piece.price &&
           bin.material == stock_piece.material
end

function to_result_stock_piece(bin::GuillotineBin)
    return ResultStockPiece(
        width=bin.width,
        length=bin.length,
        pattern_direction=bin.pattern_direction,
        cut_pieces=[to_result_cut_piece(piece) for piece in bin.cut_pieces],
        waste_pieces=copy(bin.free_rects),
        price=bin.price,
        material=bin.material
    )
end

# Implementation details

function insert_with_heuristics!(bin::GuillotineBin, cut_piece::CutPieceWithId, 
                                merge::Bool, rect_choice::FreeRectChoiceHeuristic,
                                split_method::SplitHeuristic, prefer_rotated::Bool)
    
    placement = find_placement_for_cut_piece(bin, cut_piece, rect_choice, prefer_rotated)
    
    if placement === nothing
        return false
    end
    
    used_piece, free_index = placement
    
    # Remove the used free rectangle and split it
    free_rect = splice!(bin.free_rects, free_index)
    split_free_rect_by_heuristic!(bin, free_rect, used_piece.rect, split_method)
    
    if merge
        merge_free_rects!(bin)
    end
    
    push!(bin.cut_pieces, used_piece)
    return true
end

function find_placement_for_cut_piece(bin::GuillotineBin, cut_piece::CutPieceWithId,
                                    rect_choice::FreeRectChoiceHeuristic, prefer_rotated::Bool)
    best_rect = Rect()
    best_score = typemax(Int)
    best_fit = FitNone
    best_index = 0
    
    for (i, free_rect) in enumerate(bin.free_rects)
        fit = fit_cut_piece(free_rect, bin.pattern_direction, cut_piece, prefer_rotated)
        
        if fit == UprightExact
            best_rect = Rect(x=free_rect.x, y=free_rect.y, 
                           width=cut_piece.width, length=cut_piece.length)
            best_fit = fit
            best_index = i
            break
        elseif fit == RotatedExact
            best_rect = Rect(x=free_rect.x, y=free_rect.y,
                           width=cut_piece.length, length=cut_piece.width)
            best_fit = fit
            best_index = i
            break
        elseif fit == Upright
            score = score_by_heuristic(cut_piece.width, cut_piece.length, free_rect, rect_choice)
            if score < best_score
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.width, length=cut_piece.length)
                best_score = score
                best_fit = fit
                best_index = i
            end
        elseif fit == Rotated
            score = score_by_heuristic(cut_piece.length, cut_piece.width, free_rect, rect_choice)
            if score < best_score
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.length, length=cut_piece.width)
                best_score = score
                best_fit = fit
                best_index = i
            end
        end
    end
    
    if best_index == 0
        return nothing
    end
    
    is_rotated = (best_fit == Rotated || best_fit == RotatedExact)
    pattern_direction = is_rotated ? rotated(cut_piece.pattern_direction) : cut_piece.pattern_direction
    
    used_piece = UsedCutPiece(
        id=cut_piece.id,
        external_id=cut_piece.external_id,
        rect=best_rect,
        pattern_direction=pattern_direction,
        is_rotated=is_rotated,
        can_rotate=cut_piece.can_rotate,
        material=cut_piece.material
    )
    
    return (used_piece, best_index)
end

function score_by_heuristic(width::Float64, length::Float64, free_rect::Rect, 
                          rect_choice::FreeRectChoiceHeuristic)
    if rect_choice == BestAreaFit
        return score_best_area_fit(width, length, free_rect)
    elseif rect_choice == BestShortSideFit
        return score_best_short_side_fit(width, length, free_rect)
    elseif rect_choice == BestLongSideFit
        return score_best_long_side_fit(width, length, free_rect)
    elseif rect_choice == WorstAreaFit
        return score_worst_area_fit(width, length, free_rect)
    elseif rect_choice == WorstShortSideFit
        return score_worst_short_side_fit(width, length, free_rect)
    elseif rect_choice == WorstLongSideFit
        return score_worst_long_side_fit(width, length, free_rect)
    elseif rect_choice == SmallestY
        return free_rect.y
    else
        return 0
    end
end

function score_best_area_fit(width::Float64, length::Float64, free_rect::Rect)
    return (free_rect.width * free_rect.length) - (width * length)
end

function score_best_short_side_fit(width::Float64, length::Float64, free_rect::Rect)
    leftover_horizontal = free_rect.width - width
    leftover_vertical = free_rect.length - length
    return min(leftover_horizontal, leftover_vertical)
end

function score_best_long_side_fit(width::Float64, length::Float64, free_rect::Rect)
    leftover_horizontal = free_rect.width - width
    leftover_vertical = free_rect.length - length
    return max(leftover_horizontal, leftover_vertical)
end

score_worst_area_fit(width::Float64, length::Float64, free_rect::Rect) = 
    -score_best_area_fit(width, length, free_rect)

score_worst_short_side_fit(width::Float64, length::Float64, free_rect::Rect) = 
    -score_best_short_side_fit(width, length, free_rect)

score_worst_long_side_fit(width::Float64, length::Float64, free_rect::Rect) = 
    -score_best_long_side_fit(width, length, free_rect)

function split_free_rect_by_heuristic!(bin::GuillotineBin, free_rect::Rect, rect::Rect,
                                     method::SplitHeuristic)
    # Compute leftover dimensions
    w = free_rect.width - rect.width
    h = free_rect.length - rect.length
    
    # Choose split axis based on heuristic
    split_horizontal = if method == ShorterLeftoverAxis
        w <= h
    elseif method == LongerLeftoverAxis
        w > h
    elseif method == MinimizeArea
        rect.width * h > w * rect.length
    elseif method == MaximizeArea
        rect.width * h <= w * rect.length
    elseif method == ShorterAxis
        free_rect.width <= free_rect.length
    elseif method == LongerAxis
        free_rect.width > free_rect.length
    else
        false
    end
    
    split_axis = split_horizontal ? Horizontal : Vertical
    split_free_rect_along_axis!(bin, free_rect, rect, split_axis)
end

function split_free_rect_along_axis!(bin::GuillotineBin, free_rect::Rect, rect::Rect, 
                                   split_axis::SplitAxis)
    bottom_width, right_length = if split_axis == Horizontal
        free_rect.width, rect.length
    else
        rect.width, free_rect.length
    end
    
    # Account for blade width when calculating remaining space
    bottom_length = if free_rect.length - rect.length > bin.blade_width
        free_rect.length - rect.length - bin.blade_width
    else
        0
    end
    
    right_width = if free_rect.width - rect.width > bin.blade_width
        free_rect.width - rect.width - bin.blade_width
    else
        0
    end
    
    # Add new rectangles if they're not degenerate
    if bottom_width > 0 && bottom_length > 0
        bottom = Rect(
            x=free_rect.x,
            y=free_rect.y + rect.length + bin.blade_width,
            width=bottom_width,
            length=bottom_length
        )
        push!(bin.free_rects, bottom)
    end
    
    if right_width > 0 && right_length > 0
        right = Rect(
            x=free_rect.x + rect.width + bin.blade_width,
            y=free_rect.y,
            width=right_width,
            length=right_length
        )
        push!(bin.free_rects, right)
    end
end

function merge_free_rects!(bin::GuillotineBin)
    # Merge adjacent rectangles
    i = length(bin.free_rects)
    while i >= 1
        j = length(bin.free_rects)
        while j > i
            if can_merge_rects(bin.free_rects[i], bin.free_rects[j], bin.blade_width)
                # Merge j into i and remove j
                bin.free_rects[i] = merge_rects(bin.free_rects[i], bin.free_rects[j], bin.blade_width)
                splice!(bin.free_rects, j)
            end
            j -= 1
        end
        i -= 1
    end
end

function can_merge_rects(rect1::Rect, rect2::Rect, blade_width::Float64)
    # Check if rectangles can be merged horizontally or vertically
    if rect1.width == rect2.width && rect1.x == rect2.x
        # Same width and x position - check if they're adjacent vertically
        return (rect1.y == rect2.y + rect2.length + blade_width) ||
               (rect1.y + rect1.length + blade_width == rect2.y)
    elseif rect1.length == rect2.length && rect1.y == rect2.y
        # Same length and y position - check if they're adjacent horizontally
        return (rect1.x == rect2.x + rect2.width + blade_width) ||
               (rect1.x + rect1.width + blade_width == rect2.x)
    end
    return false
end

function merge_rects(rect1::Rect, rect2::Rect, blade_width::Float64)
    if rect1.width == rect2.width && rect1.x == rect2.x
        # Merge vertically
        min_y = min(rect1.y, rect2.y)
        max_y = max(rect1.y + rect1.length, rect2.y + rect2.length)
        return Rect(x=rect1.x, y=min_y, width=rect1.width, length=max_y - min_y)
    else
        # Merge horizontally
        min_x = min(rect1.x, rect2.x)
        max_x = max(rect1.x + rect1.width, rect2.x + rect2.width)
        return Rect(x=min_x, y=rect1.y, width=max_x - min_x, length=rect1.length)
    end
end