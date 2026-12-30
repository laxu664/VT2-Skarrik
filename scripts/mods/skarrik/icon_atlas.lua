local atlas={}
local material="skarrik_skill_sheet"
local function tile(key,index,size)
    local x,y=index%4*128,math.floor(index/4)*128
    atlas[key]={texture_name=key,size={size,size},uv00={(x+3)/512,(y+3)/1024},
        uv11={(x+125)/512,(y+125)/1024},material_name=material,masked_material_name=material.."_masked",
        saturated_material_name=material.."_saturated",masked_saturated_material_name=material.."_masked_saturated",
        point_sample_material_name=material,masked_point_sample_material_name=material.."_masked",
        masked_saturated_point_sample_material_name=material.."_masked_saturated",viewport_mask_material_name=material,
        offscreen_material_name=material,masked_offscreen_material_name=material.."_masked",
        masked_point_sample_offscreen_material_name=material.."_masked",point_sample_offscreen_material_name=material,
        saturated_offscreen_material_name=material.."_saturated"}
end
-- The first 21 cells are unique to this career. Leave the equipment UVs alone.
local badges={
    "skarrik_icon_reap","skarrik_icon_blood","skarrik_icon_vanguard",
    "skarrik_icon_claw","skarrik_icon_crush","skarrik_icon_hoard",
    "skarrik_icon_stagger","skarrik_icon_smite","skarrik_icon_power",
    "skarrik_icon_ring","skarrik_icon_fang","skarrik_icon_swarm",
    "skarrik_icon_wrath","skarrik_icon_supply","skarrik_icon_guard",
    "skarrik_icon_barb","skarrik_icon_heart","skarrik_icon_fan",
    "skarrik_icon_rack","skarrik_icon_spike","skarrik_icon_order",
}
for i,name in ipairs(badges) do tile(name,i-1,80) end
for i,name in ipairs({"halberd","blades","back_spike"}) do
    tile("skarrik_item_"..name,23+i,80)
    local hud="skarrik_hud_"..name
    for _,suffix in ipairs({"","_lit","_glow"}) do tile(hud..suffix,27+i,40) end
end
return atlas
