const constant = @import("constant.zig");
const FALSE = constant.FALSE;
const TRUE = constant.TRUE;

pub const vulkan_call_conv: std.builtin.CallingConvention = if (builtin.os.tag == .windows and builtin.cpu.arch == .x86)
    .Stdcall
else if (builtin.abi == .android and (builtin.cpu.arch.isArm() or builtin.cpu.arch.isThumb()) and std.Target.arm.featureSetHas(builtin.cpu.features, .has_v7) and builtin.cpu.arch.ptrBitWidth() == 32)
    // On Android 32-bit ARM targets, Vulkan functions use the "hardfloat"
    // calling convention, i.e. float parameters are passed in registers. This
    // is true even if the rest of the application passes floats on the stack,
    // as it does by default when compiling for the armeabi-v7a NDK ABI.
    .AAPCSVFP
else
    .C;
// Note: Keep in sync with flag_functions
pub fn FlagsMixin(comptime FlagsType: type) type {
    return struct {
        pub const IntType = @typeInfo(FlagsType).@"struct".backing_integer.?;
        pub fn toInt(self: FlagsType) IntType {
            return @bitCast(self);
        }
        pub fn fromInt(flags: IntType) FlagsType {
            return @bitCast(flags);
        }
        pub fn merge(lhs: FlagsType, rhs: FlagsType) FlagsType {
            return fromInt(toInt(lhs) | toInt(rhs));
        }
        pub fn intersect(lhs: FlagsType, rhs: FlagsType) FlagsType {
            return fromInt(toInt(lhs) & toInt(rhs));
        }
        pub fn complement(self: FlagsType) FlagsType {
            return fromInt(~toInt(self));
        }
        pub fn subtract(lhs: FlagsType, rhs: FlagsType) FlagsType {
            return fromInt(toInt(lhs) & toInt(rhs.complement()));
        }
        pub fn contains(lhs: FlagsType, rhs: FlagsType) bool {
            return toInt(intersect(lhs, rhs)) == toInt(rhs);
        }
    };
}
// Note: Keep in sync with flag_functions
fn FlagFormatMixin(comptime FlagsType: type) type {
    return struct {
        pub fn format(
            self: FlagsType,
            comptime _: []const u8,
            _: std.fmt.FormatOptions,
            writer: anytype,
        ) !void {
            try writer.writeAll(@typeName(FlagsType) ++ "{");
            var first = true;
            @setEvalBranchQuota(100_000);
            inline for (comptime std.meta.fieldNames(FlagsType)) |name| {
                if (name[0] == '_') continue;
                if (@field(self, name)) {
                    if (first) {
                        try writer.writeAll(" ." ++ name);
                        first = false;
                    } else {
                        try writer.writeAll(", ." ++ name);
                    }
                }
            }
            if (!first) try writer.writeAll(" ");
            try writer.writeAll("}");
        }
    };
}
