local atlas = {}
local material = "skarrik_selection"
local portrait = "skarrik_warlord_portrait"
-- 512x640 artwork on the left, independent 4x shield in the right gutter.
-- Crop in source pixels. The widget dimensions remain the game's own.
local function crop(name, width, height, x, y, w, h)
    assert(x>=0 and y>=0 and x+w<=768 and y+h<=640 and w*height==h*width)
    atlas[name] = {
        texture_name = name, size = {width, height},
        uv00 = {x/768, y/640}, uv11 = {(x+w)/768, (y+h)/640},
        material_name = material, masked_material_name = material .. "_masked",
        saturated_material_name = material .. "_saturated",
        masked_saturated_material_name = material .. "_masked_saturated",
        point_sample_material_name = material, masked_point_sample_material_name = material .. "_masked",
        masked_saturated_point_sample_material_name = material .. "_masked_saturated",
        viewport_mask_material_name = material, offscreen_material_name = material,
        masked_offscreen_material_name = material .. "_masked", point_sample_offscreen_material_name = material,
        masked_point_sample_offscreen_material_name = material .. "_masked", saturated_offscreen_material_name = material .. "_saturated",
    }
end
crop("medium_" .. portrait, 110, 130, 21, 19, 462, 546)
crop("small_" .. portrait, 60, 70, 520, 8, 240, 280)
crop(portrait .. "_picking", 72, 130, 82, 20, 324, 585)
crop(portrait .. "_thumbnail", 64, 64, 37, 63, 432, 432)
-- Pact row emblem, copied at native scale from the approved A2 pair.
crop("skarrik_faction_icon", 80, 80, 536, 424, 80, 80)
crop("skarrik_faction_icon_glow", 80, 80, 664, 424, 80, 80)
-- Top view of the Skarrik pawn, same dimensions as the five hero tokens.
crop("skarrik_wastes_token", 108, 108, 584, 520, 108, 108)
return atlas
