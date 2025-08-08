"""
Implementation of the Maximal Rectangles Algorithm for bin packing.

Based on "A Thousand Ways to Pack the Bin" by Jukka Jylänki.
This algorithm is suitable for nested cutting (like CNC) where cuts can start
and stop in the middle of the stock piece.
"""

using ..CutOptimizer: PatternDirection, CutPieceWithId, UsedCutPiece, StockPiece,
                     ResultStockPiece, ResultCutPiece, Rect, Fit, FitNone, Upright,
                     Rotated, UprightExact, RotatedExact, fit_cut_piece,
                     to_result_cut_piece, is_none, is_upright, is_rotated, contains, rotated
using ..Bins: AbstractBin, AbstractHeuristic, area_fitness
using ..Bins.Guillotine: RotateCutPieceHeuristic, PreferUpright, PreferRotated
using Random
using Parameters

# Heuristics for selecting free rectangles in MaxRects
@enum MaxRectsFreeRectChoiceHeuristic begin
    BestShortSideFit = 1
    BestLongSideFit = 2
    BestAreaFit = 3
    BottomLeftRule = 4
    ContactPointRule = 5
end

# Combined heuristic type for MaxRectsBin
const MaxRectsHeuristic = Tuple{MaxRectsFreeRectChoiceHeuristic, RotateCutPieceHeuristic}

"""
MaxRects bin packing implementation.
Suitable for cutting operations that allow nested cuts (CNC routers, laser cutters).
"""
@with_kw mutable struct MaxRectsBin <: AbstractBin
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
function new_bin(::Type{MaxRectsBin}, width::Float64, length::Float64, blade_width::Float64,
                pattern_direction::PatternDirection, price::Int, material::Material = DEFAULT_MATERIAL)
    return MaxRectsBin(
        width=width,
        length=length,
        blade_width=blade_width,
        pattern_direction=pattern_direction,
        price=price,
        material=material
    )
end

function fitness(bin::MaxRectsBin)
    # Calculate used area including blade width compensation
    half_blade_width = bin.blade_width / 2.0
    used_area = sum(bin.cut_pieces) do piece
        rect = piece.rect
        # Add blade width compensation at edges
        width = rect.width +
                min(rect.x, half_blade_width) +
                min(bin.width - rect.width - rect.x, half_blade_width)
        
        length = rect.length +
                 min(rect.y, half_blade_width) +
                 min(bin.length - rect.length - rect.y, half_blade_width)
        
        width * length
    end
    
    total_area = bin.width * bin.length
    if total_area == 0
        return 0.0
    end
    
    base_fitness = used_area / total_area
    # Penalty for fragmentation
    fragmentation_penalty = length(bin.free_rects) * 0.01
    return (base_fitness^(2.0 + fragmentation_penalty))
end

price(bin::MaxRectsBin) = bin.price

function remove_cut_pieces!(bin::MaxRectsBin, pieces_to_remove)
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
    
    return old_len - length(bin.cut_pieces)
end

cut_pieces(bin::MaxRectsBin) = bin.cut_pieces

function possible_heuristics(::Type{MaxRectsBin})
    heuristics = MaxRectsHeuristic[]
    
    for rect_choice in instances(MaxRectsFreeRectChoiceHeuristic)
        for rotate_pref in instances(RotateCutPieceHeuristic)
            push!(heuristics, (rect_choice, rotate_pref))
        end
    end
    
    return heuristics
end

function insert_cut_piece_with_heuristic!(bin::MaxRectsBin, cut_piece::CutPieceWithId,
                                        heuristic::MaxRectsHeuristic)
    rect_choice, rotate_pref = heuristic
    prefer_rotated = (rotate_pref == PreferRotated)
    
    return insert_with_heuristics!(bin, cut_piece, rect_choice, prefer_rotated)
end

function insert_cut_piece_random_heuristic!(bin::MaxRectsBin, cut_piece::CutPieceWithId, rng::AbstractRNG)
    heuristics = possible_heuristics(MaxRectsBin)
    heuristic = rand(rng, heuristics)
    return insert_cut_piece_with_heuristic!(bin, cut_piece, heuristic)
end

function matches_stock_piece(bin::MaxRectsBin, stock_piece::StockPiece)
    return bin.width == stock_piece.width &&
           bin.length == stock_piece.length &&
           bin.pattern_direction == stock_piece.pattern_direction &&
           bin.price == stock_piece.price &&
           bin.material == stock_piece.material
end

function to_result_stock_piece(bin::MaxRectsBin)
    # Make free rectangles disjoint before returning
    temp_bin = deepcopy(bin)
    make_free_rects_disjoint!(temp_bin)
    
    return ResultStockPiece(
        width=bin.width,
        length=bin.length,
        pattern_direction=bin.pattern_direction,
        cut_pieces=[to_result_cut_piece(piece) for piece in bin.cut_pieces],
        waste_pieces=copy(temp_bin.free_rects),
        price=bin.price,
        material=bin.material
    )
end

# Implementation details

function insert_with_heuristics!(bin::MaxRectsBin, cut_piece::CutPieceWithId,
                                rect_choice::MaxRectsFreeRectChoiceHeuristic, prefer_rotated::Bool)
    
    placement = find_placement_for_cut_piece(bin, cut_piece, rect_choice, prefer_rotated)
    
    if placement === nothing
        return false
    end
    
    best_rect, is_rotated = placement
    
    # Split free rectangles around the placed piece
    for i in length(bin.free_rects):-1:1
        split_free_rect!(bin, i, best_rect)
    end
    
    # Remove free rectangles that are contained by other free rectangles
    prune_free_rects!(bin)
    
    # Create and add the used piece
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
    
    push!(bin.cut_pieces, used_piece)
    return true
end

function find_placement_for_cut_piece(bin::MaxRectsBin, cut_piece::CutPieceWithId,
                                    rect_choice::MaxRectsFreeRectChoiceHeuristic, prefer_rotated::Bool)
    
    if rect_choice == BottomLeftRule
        return find_placement_bottom_left(bin, cut_piece, prefer_rotated)
    elseif rect_choice == BestShortSideFit
        return find_placement_best_short_side_fit(bin, cut_piece, prefer_rotated)
    elseif rect_choice == BestLongSideFit
        return find_placement_best_long_side_fit(bin, cut_piece, prefer_rotated)
    elseif rect_choice == BestAreaFit
        return find_placement_best_area_fit(bin, cut_piece, prefer_rotated)
    elseif rect_choice == ContactPointRule
        return find_placement_contact_point(bin, cut_piece, prefer_rotated)
    else
        return nothing
    end
end

function find_placement_bottom_left(bin::MaxRectsBin, cut_piece::CutPieceWithId, prefer_rotated::Bool)
    best_rect = Rect()
    best_y = typemax(Float64)
    best_x = typemax(Float64)
    best_fit = FitNone
    
    for free_rect in bin.free_rects
        fit = fit_cut_piece(free_rect, bin.pattern_direction, cut_piece, prefer_rotated)
        
        if is_upright(fit)
            top_side_y = free_rect.y + cut_piece.length
            # Favor bottom edge strongly, then leftmost position
            if top_side_y < best_y || (top_side_y == best_y && free_rect.x < best_x)
                # Check if this placement leaves reasonable space for similar-sized pieces
                remaining_width = bin.width - (free_rect.x + cut_piece.width + bin.blade_width)
                # Prefer placements that leave space for other pieces of similar width
                if remaining_width >= cut_piece.width || free_rect.x == 0
                    best_rect = Rect(x=free_rect.x, y=free_rect.y,
                                   width=cut_piece.width, length=cut_piece.length)
                    best_y = top_side_y
                    best_x = free_rect.x
                    best_fit = fit
                end
            end
        elseif is_rotated(fit)
            top_side_y = free_rect.y + cut_piece.width
            # Favor bottom edge strongly, then leftmost position
            if top_side_y < best_y || (top_side_y == best_y && free_rect.x < best_x)
                # Check if this placement leaves reasonable space for similar-sized pieces
                remaining_width = bin.width - (free_rect.x + cut_piece.length + bin.blade_width)
                # Prefer placements that leave space for other pieces of similar length (when rotated)
                if remaining_width >= cut_piece.length || free_rect.x == 0
                    best_rect = Rect(x=free_rect.x, y=free_rect.y,
                                   width=cut_piece.length, length=cut_piece.width)
                    best_y = top_side_y
                    best_x = free_rect.x
                    best_fit = fit
                end
            end
        end
    end
    
    return is_none(best_fit) ? nothing : (best_rect, is_rotated(best_fit))
end

function find_placement_best_short_side_fit(bin::MaxRectsBin, cut_piece::CutPieceWithId, prefer_rotated::Bool)
    best_rect = Rect()
    best_short_side_fit = typemax(Float64)
    best_long_side_fit = typemax(Float64)
    best_fit = FitNone
    
    for free_rect in bin.free_rects
        fit = fit_cut_piece(free_rect, bin.pattern_direction, cut_piece, prefer_rotated)
        
        if is_upright(fit)
            leftover_horiz = abs(free_rect.width - cut_piece.width)
            leftover_vert = abs(free_rect.length - cut_piece.length)
            short_side_fit = min(leftover_horiz, leftover_vert)
            long_side_fit = max(leftover_horiz, leftover_vert)
            
            # Add penalty for placements that create unusable fragments
            fragment_penalty = 0.0
            remaining_width = free_rect.width - cut_piece.width - bin.blade_width
            if remaining_width > 0 && remaining_width < cut_piece.width
                fragment_penalty += 1000.0  # Heavy penalty for creating narrow unusable strips
            end
            
            adjusted_short_fit = short_side_fit + fragment_penalty
            
            if adjusted_short_fit < best_short_side_fit ||
               (adjusted_short_fit == best_short_side_fit && long_side_fit < best_long_side_fit)
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.width, length=cut_piece.length)
                best_short_side_fit = adjusted_short_fit
                best_long_side_fit = long_side_fit
                best_fit = fit
            end
        elseif is_rotated(fit)
            leftover_horiz = abs(free_rect.width - cut_piece.length)
            leftover_vert = abs(free_rect.length - cut_piece.width)
            short_side_fit = min(leftover_horiz, leftover_vert)
            long_side_fit = max(leftover_horiz, leftover_vert)
            
            # Add penalty for placements that create unusable fragments
            fragment_penalty = 0.0
            remaining_width = free_rect.width - cut_piece.length - bin.blade_width
            if remaining_width > 0 && remaining_width < cut_piece.length
                fragment_penalty += 1000.0  # Heavy penalty for creating narrow unusable strips
            end
            
            adjusted_short_fit = short_side_fit + fragment_penalty
            
            if adjusted_short_fit < best_short_side_fit ||
               (adjusted_short_fit == best_short_side_fit && long_side_fit < best_long_side_fit)
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.length, length=cut_piece.width)
                best_short_side_fit = adjusted_short_fit
                best_long_side_fit = long_side_fit
                best_fit = fit
            end
        end
    end
    
    return is_none(best_fit) ? nothing : (best_rect, is_rotated(best_fit))
end

function find_placement_best_long_side_fit(bin::MaxRectsBin, cut_piece::CutPieceWithId, prefer_rotated::Bool)
    best_rect = Rect()
    best_short_side_fit = typemax(Int)
    best_long_side_fit = typemax(Int)
    best_fit = FitNone
    
    for free_rect in bin.free_rects
        fit = fit_cut_piece(free_rect, bin.pattern_direction, cut_piece, prefer_rotated)
        
        if is_upright(fit)
            leftover_horiz = abs(free_rect.width - cut_piece.width)
            leftover_vert = abs(free_rect.length - cut_piece.length)
            short_side_fit = min(leftover_horiz, leftover_vert)
            long_side_fit = max(leftover_horiz, leftover_vert)
            
            if long_side_fit < best_long_side_fit ||
               (long_side_fit == best_long_side_fit && short_side_fit < best_short_side_fit)
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.width, length=cut_piece.length)
                best_short_side_fit = short_side_fit
                best_long_side_fit = long_side_fit
                best_fit = fit
            end
        elseif is_rotated(fit)
            leftover_horiz = abs(free_rect.width - cut_piece.length)
            leftover_vert = abs(free_rect.length - cut_piece.width)
            short_side_fit = min(leftover_horiz, leftover_vert)
            long_side_fit = max(leftover_horiz, leftover_vert)
            
            if long_side_fit < best_long_side_fit ||
               (long_side_fit == best_long_side_fit && short_side_fit < best_short_side_fit)
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.length, length=cut_piece.width)
                best_short_side_fit = short_side_fit
                best_long_side_fit = long_side_fit
                best_fit = fit
            end
        end
    end
    
    return is_none(best_fit) ? nothing : (best_rect, is_rotated(best_fit))
end

function find_placement_best_area_fit(bin::MaxRectsBin, cut_piece::CutPieceWithId, prefer_rotated::Bool)
    best_rect = Rect()
    best_area_fit = typemax(Float64)
    best_short_side_fit = typemax(Float64)
    best_fit = FitNone
    
    for free_rect in bin.free_rects
        free_rect_area = free_rect.width * free_rect.length
        cut_piece_area = cut_piece.width * cut_piece.length
        
        if cut_piece_area > free_rect_area
            continue
        end
        
        area_fit = free_rect_area - cut_piece_area
        fit = fit_cut_piece(free_rect, bin.pattern_direction, cut_piece, prefer_rotated)
        
        if is_upright(fit)
            leftover_horiz = abs(free_rect.width - cut_piece.width)
            leftover_vert = abs(free_rect.length - cut_piece.length)
            short_side_fit = min(leftover_horiz, leftover_vert)
            
            if area_fit < best_area_fit ||
               (area_fit == best_area_fit && short_side_fit < best_short_side_fit)
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.width, length=cut_piece.length)
                best_area_fit = area_fit
                best_short_side_fit = short_side_fit
                best_fit = fit
            end
        elseif is_rotated(fit)
            leftover_horiz = abs(free_rect.width - cut_piece.length)
            leftover_vert = abs(free_rect.length - cut_piece.width)
            short_side_fit = min(leftover_horiz, leftover_vert)
            
            if area_fit < best_area_fit ||
               (area_fit == best_area_fit && short_side_fit < best_short_side_fit)
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.length, length=cut_piece.width)
                best_area_fit = area_fit
                best_short_side_fit = short_side_fit
                best_fit = fit
            end
        end
    end
    
    return is_none(best_fit) ? nothing : (best_rect, is_rotated(best_fit))
end

function find_placement_contact_point(bin::MaxRectsBin, cut_piece::CutPieceWithId, prefer_rotated::Bool)
    best_rect = Rect()
    best_contact_score = 0
    best_fit = FitNone
    
    for free_rect in bin.free_rects
        fit = fit_cut_piece(free_rect, bin.pattern_direction, cut_piece, prefer_rotated)
        
        if is_upright(fit)
            score = contact_point_score(bin, free_rect.x, free_rect.y, cut_piece.width, cut_piece.length)
            if score > best_contact_score || is_none(best_fit)
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.width, length=cut_piece.length)
                best_contact_score = score
                best_fit = fit
            end
        elseif is_rotated(fit)
            score = contact_point_score(bin, free_rect.x, free_rect.y, cut_piece.length, cut_piece.width)
            if score > best_contact_score || is_none(best_fit)
                best_rect = Rect(x=free_rect.x, y=free_rect.y,
                               width=cut_piece.length, length=cut_piece.width)
                best_contact_score = score
                best_fit = fit
            end
        end
    end
    
    return is_none(best_fit) ? nothing : (best_rect, is_rotated(best_fit))
end

function contact_point_score(bin::MaxRectsBin, x::Float64, y::Float64, width::Float64, length::Float64)
    score = 0.0
    
    # Score contact with bin edges - favor bottom edge heavily
    if x == 0 || x + width == bin.width
        score += length
    end
    
    if y == 0 
        score += width * 2.0  # Heavily favor bottom edge placement
    elseif y + length == bin.length
        score += width
    end
    
    # Score contact with existing cut pieces - heavily favor horizontal adjacency
    for cut_piece in bin.cut_pieces
        rect = cut_piece.rect
        # Horizontal adjacency (side-by-side) - heavily weighted
        if rect.x == x + width || rect.x + rect.width == x
            contact_length = common_interval_length(rect.y, rect.y + rect.length, y, y + length)
            score += contact_length * 3.0  # 3x weight for horizontal adjacency
        end
        
        # Vertical adjacency (stacking) - normal weight
        if rect.y == y + length || rect.y + rect.length == y
            contact_width = common_interval_length(rect.x, rect.x + rect.width, x, x + width)
            score += contact_width
        end
    end
    
    return score
end

function common_interval_length(start1::Float64, end1::Float64, start2::Float64, end2::Float64)
    if end1 < start2 || end2 < start1
        return 0.0
    else
        return min(end1, end2) - max(start1, start2)
    end
end

function split_free_rect!(bin::MaxRectsBin, free_rect_index::Int, rect::Rect)
    if free_rect_index > length(bin.free_rects)
        return
    end
    
    free_rect = bin.free_rects[free_rect_index]
    
    # Account for blade width
    expanded_rect = Rect(
        x = max(0, rect.x - bin.blade_width),
        y = max(0, rect.y - bin.blade_width),
        width = min(bin.width - max(0, rect.x - bin.blade_width),
                   rect.width + rect.x - max(0, rect.x - bin.blade_width) + bin.blade_width),
        length = min(bin.length - max(0, rect.y - bin.blade_width),
                    rect.length + rect.y - max(0, rect.y - bin.blade_width) + bin.blade_width)
    )
    
    # Check if rectangles intersect
    if expanded_rect.x >= free_rect.x + free_rect.width ||
       expanded_rect.x + expanded_rect.width <= free_rect.x ||
       expanded_rect.y >= free_rect.y + free_rect.length ||
       expanded_rect.y + expanded_rect.length <= free_rect.y
        return
    end
    
    new_rects = Rect[]
    
    # Create new rectangles from splitting
    if expanded_rect.x < free_rect.x + free_rect.width && expanded_rect.x + expanded_rect.width > free_rect.x
        # New rect above
        if expanded_rect.y > free_rect.y && expanded_rect.y < free_rect.y + free_rect.length
            new_rect = Rect(
                x=free_rect.x,
                y=free_rect.y,
                width=free_rect.width,
                length=expanded_rect.y - free_rect.y
            )
            push!(new_rects, new_rect)
        end
        
        # New rect below
        if expanded_rect.y + expanded_rect.length < free_rect.y + free_rect.length
            new_rect = Rect(
                x=free_rect.x,
                y=expanded_rect.y + expanded_rect.length,
                width=free_rect.width,
                length=free_rect.y + free_rect.length - expanded_rect.y - expanded_rect.length
            )
            push!(new_rects, new_rect)
        end
    end
    
    if expanded_rect.y < free_rect.y + free_rect.length && expanded_rect.y + expanded_rect.length > free_rect.y
        # New rect to the left
        if expanded_rect.x > free_rect.x && expanded_rect.x < free_rect.x + free_rect.width
            new_rect = Rect(
                x=free_rect.x,
                y=free_rect.y,
                width=expanded_rect.x - free_rect.x,
                length=free_rect.length
            )
            push!(new_rects, new_rect)
        end
        
        # New rect to the right
        if expanded_rect.x + expanded_rect.width < free_rect.x + free_rect.width
            new_rect = Rect(
                x=expanded_rect.x + expanded_rect.width,
                y=free_rect.y,
                width=free_rect.x + free_rect.width - expanded_rect.x - expanded_rect.width,
                length=free_rect.length
            )
            push!(new_rects, new_rect)
        end
    end
    
    # Replace the original free rect with new ones
    splice!(bin.free_rects, free_rect_index)
    append!(bin.free_rects, new_rects)
end

function prune_free_rects!(bin::MaxRectsBin)
    # Remove free rects that are contained by other free rects
    i = 1
    while i <= length(bin.free_rects)
        j = i + 1
        while j <= length(bin.free_rects)
            if contains(bin.free_rects[j], bin.free_rects[i])
                splice!(bin.free_rects, i)
                i -= 1
                break
            elseif contains(bin.free_rects[i], bin.free_rects[j])
                splice!(bin.free_rects, j)
                j -= 1
            end
            j += 1
        end
        i += 1
    end
end

function make_free_rects_disjoint!(bin::MaxRectsBin)
    original_length = length(bin.free_rects)
    
    for i in original_length:-1:1
        for j in (i+1):original_length
            if j > length(bin.free_rects) || i > length(bin.free_rects)
                break
            end
            
            if i >= length(bin.free_rects) || j >= length(bin.free_rects)
                continue
            end
            
            rect_i_area = bin.free_rects[i].width * bin.free_rects[i].length
            rect_j_area = bin.free_rects[j].width * bin.free_rects[j].length
            
            if rect_i_area > rect_j_area
                split_free_rect!(bin, j, bin.free_rects[i])
            else
                split_free_rect!(bin, i, bin.free_rects[j])
            end
        end
    end
end