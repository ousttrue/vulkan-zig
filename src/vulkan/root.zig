pub const constant = @import("constant.zig");
pub const TRUE = constant.TRUE;
pub const FALSE = constant.FALSE;
pub const decl = @import("decl.zig");

pub const wrapper = @import("wrapper.zig");
pub const BaseWrapper = wrapper.BaseWrapper;
pub const InstanceWrapper = wrapper.InstanceWrapper;
pub const DeviceWrapper = wrapper.DeviceWrapper;

pub const proxy = @import("proxy.zig");
pub const InstanceProxy = proxy.InstanceProxy;
pub const DeviceProxy = proxy.DeviceProxy;
pub const CommandBufferProxy = proxy.CommandBufferProxy;
