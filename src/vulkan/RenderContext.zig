const std = @import("std");
const reg = @import("registry.zig");

const Self = @This();

allocator: std.mem.Allocator,
registry: *const reg.Registry,
decls_by_name: std.StringArrayHashMap(reg.DeclarationType),
structure_types: std.StringHashMap(void),
have_video: bool,

pub fn init(
    allocator: std.mem.Allocator,
    registry: *const reg.Registry,
    have_video: bool,
) !Self {
    var decls_by_name = std.StringArrayHashMap(reg.DeclarationType).init(allocator);
    errdefer decls_by_name.deinit();

    for (registry.decls) |*decl| {
        const result = try decls_by_name.getOrPut(decl.name);
        if (result.found_existing) {
            // Allow overriding 'foreign' types. These are for example the Vulkan Video types
            // declared as foreign type in the vk.xml, then defined in video.xml. Sometimes
            // this also includes types like uint32_t, for these we don't really care.
            // Just make sure to keep the non-foreign variant.
            if (result.value_ptr.* == .foreign) {
                result.value_ptr.* = decl.decl_type;
            } else if (decl.decl_type == .foreign) {
                // Foreign type trying to override a non-foreign one. Just keep the current
                // one, and don't generate an error.
            } else {
                std.log.err("duplicate registry entry '{s}'", .{decl.name});
                return error.InvalidRegistry;
            }
        } else {
            result.value_ptr.* = decl.decl_type;
        }
    }

    const vk_structure_type_decl = decls_by_name.get("VkStructureType") orelse return error.InvalidRegistry;
    const vk_structure_type = switch (vk_structure_type_decl) {
        .enumeration => |e| e,
        else => return error.InvalidRegistry,
    };
    var structure_types = std.StringHashMap(void).init(allocator);
    errdefer structure_types.deinit();

    for (vk_structure_type.fields) |field| {
        try structure_types.put(field.name, {});
    }

    return Self{
        .allocator = allocator,
        .registry = registry,
        .decls_by_name = decls_by_name,
        .structure_types = structure_types,
        .have_video = have_video,
    };
}

pub fn deinit(self: *Self) void {
    self.decls_by_name.deinit();
}

pub fn resolveDeclaration(self: Self, name: []const u8) ?reg.DeclarationType {
    const decl = self.decls_by_name.get(name) orelse return null;
    return self.resolveAlias(decl) catch return null;
}

pub fn resolveAlias(self: Self, start_decl: reg.DeclarationType) !reg.DeclarationType {
    var decl = start_decl;
    while (true) {
        const name = switch (decl) {
            .alias => |alias| alias.name,
            else => return decl,
        };

        decl = self.decls_by_name.get(name) orelse return error.InvalidRegistry;
    }
}
