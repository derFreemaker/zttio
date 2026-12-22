const std = @import("std");
const PrintError = std.mem.PrintError;

const CSI = @import("ctlseqs.zig").CSI;
const ListSeparator = @import("list_separator.zig");

pub const Styling = packed struct(u128) {
    pub const reset = CSI ++ "0m";

    pub const inherit = Styling{
        .fg = .inherit,
        .bg = .inherit,
        .thickness = .inherit,
        .attrs = .inherit,
        .underline = .inherit,
    };

    fg: Color = .normal(.default),
    bg: Color = .normal(.default),
    thickness: Thickness = .default,
    attrs: Attributes = .{},
    underline: Underline = .{},
    reserved: u33 = 0,

    pub inline fn eql(self: Styling, other: Styling) bool {
        return @backingInt(self) == @backingInt(other);
    }

    pub fn diff(self: *const Styling, other: *const Styling) Styling {
        return Styling{
            .fg = self.fg.diff(other.fg),
            .bg = self.bg.diff(other.bg),
            .thickness = self.thickness.diff(other.thickness),
            .attrs = self.attrs.diff(other.attrs),
            .underline = self.underline.diff(other.underline),
        };
    }

    pub fn print(self: *const Styling, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        if (self.eql(.inherit)) {
            return;
        }

        try writer.writeAll(CSI);
        var sep = ListSeparator.init(";");

        if (!self.fg.eql(.inherit)) {
            try sep.print(writer);

            var buf: [Color.MAX_NEEDED_BUF_SPACE]u8 = undefined;
            try writer.writeAll(self.fg.printAsArg(&buf, .foreground) catch unreachable);
        }

        if (!self.bg.eql(.inherit)) {
            try sep.print(writer);

            var buf: [Color.MAX_NEEDED_BUF_SPACE]u8 = undefined;
            try writer.writeAll(self.bg.printAsArg(&buf, .background) catch unreachable);
        }

        if (self.thickness != .inherit) {
            try sep.print(writer);
            try writer.writeAll(self.thickness.arg());
        }

        if (!self.attrs.eql(.inherit)) {
            try sep.print(writer);

            var buf: [Attributes.MAX_NEEDED_PRINT_SPACE]u8 = undefined;
            try writer.writeAll(self.attrs.printAsArg(&buf) catch unreachable);
        }

        try writer.writeByte('m');

        if (!self.underline.eql(.inherit)) {
            // we print an underline so that terminals which do not support
            // colored/styled underlines at least show an underline
            try writer.writeAll(CSI ++ "4m");

            try self.underline.print(writer);
        }
    }

    // redirect
    pub const format = print;

    pub const Color = packed struct(u26) {
        pub const Tag = enum(u2) {
            inherit,
            c8,
            b8,
            rgb8,
        };

        pub const inherit: Color = .{
            .tag = .inherit,
            .data = 0,
        };

        tag: Tag,
        data: u24,

        pub fn normal(c8: Color8) Color {
            return Color{
                .tag = .c8,
                .data = @backingInt(c8),
            };
        }

        pub fn getNormal(self: Color) Color8 {
            std.debug.assert(self.tag == .c8);
            return @fromBackingInt(@intCast(self.data));
        }

        pub fn bit8(b8: u8) Color {
            return Color{
                .tag = .b8,
                .data = b8,
            };
        }

        pub fn getBit8(self: Color) u8 {
            std.debug.assert(self.tag == .b8);
            return @intCast(self.data);
        }

        pub fn rgb(rgb8: Rgb) Color {
            return Color{
                .tag = .rgb8,
                .data = @bitCast(rgb8),
            };
        }

        pub fn getRgb(self: Color) Rgb {
            std.debug.assert(self.tag == .rgb8);
            return @bitCast(self.data);
        }

        pub fn eql(self: Color, other: Color) bool {
            return @backingInt(self) == @backingInt(other);
        }

        pub fn diff(self: Color, other: Color) Color {
            return if (self.eql(other)) .inherit else other;
        }

        pub const MAX_NEEDED_BUF_SPACE = blk: {
            break :blk Layer.MAX_NEEDED_BUF_SPACE + 2 + (3 * 3);
        };

        pub fn printAsArg(self: Color, buf: []u8, layer: Layer) PrintError![]u8 {
            return switch (self.tag) {
                .inherit => &.{},
                .c8 => try std.mem.print(buf, "{d}", .{@backingInt(self.getNormal()) + layer.modifier()}),
                .b8 => try std.mem.print(buf, "{d};5;{d}", .{ layer.code(), self.getBit8() }),
                .rgb8 => {
                    const rgb8 = self.getRgb();
                    return try std.mem.print(buf, "{d};2;{d};{d};{d}", .{ layer.code(), rgb8.r, rgb8.g, rgb8.b });
                },
            };
        }

        pub fn print(self: Color, writer: *std.Io.Writer, layer: Layer) std.Io.Writer.Error!void {
            if (self.eql(.inherit)) {
                return;
            }

            try writer.writeAll(CSI);

            var buf: [MAX_NEEDED_BUF_SPACE]u8 = undefined;
            try writer.writeAll(self.printAsArg(buf[2..], layer) catch unreachable);

            try writer.writeByte('m');
        }

        pub const Color8 = enum(u8) {
            default = 39,

            black = 30,
            red,
            green,
            yellow,
            blue,
            magenta,
            cyan,
            white,

            bright_black = 90,
            bright_red,
            bright_green,
            bright_yellow,
            bright_blue,
            bright_magenta,
            bright_cyan,
            bright_white,
        };

        pub const Rgb = packed struct(u24) {
            r: u8,
            g: u8,
            b: u8,

            pub fn init(r: u8, g: u8, b: u8) Rgb {
                return Rgb{ .r = r, .g = g, .b = b };
            }

            pub fn eql(self: Rgb, other: Rgb) bool {
                return @backingInt(self) == @backingInt(other);
            }
        };

        pub const Layer = enum(u2) {
            foreground,
            background,
            underline,

            pub fn modifier(self: Layer) u8 {
                return switch (self) {
                    .foreground => 0,
                    .background => 10,
                    .underline => 20,
                };
            }

            pub fn code(self: Layer) u8 {
                return 38 + self.modifier();
            }

            pub const MAX_NEEDED_BUF_SPACE = 2;

            pub fn reset(self: Layer, writer: *std.Io.Writer) !void {
                return writer.print(CSI ++ "{d}m", .{self.code() + 1});
            }
        };
    };

    test "Color: normal" {
        const normal = Color.normal(.black);
        const expected = "40";

        var buf: [32]u8 = undefined;
        const actual = try normal.printAsArg(&buf, .background);

        try std.testing.expectEqualStrings(expected, actual);
    }

    test "Color: bit8" {
        const normal = Color.bit8(32);
        const expected = "38;5;32";

        var buf: [32]u8 = undefined;
        const actual = try normal.printAsArg(&buf, .foreground);

        try std.testing.expectEqualStrings(expected, actual);
    }

    test "Color: rgb" {
        const normal = Color.rgb(.{ .r = 12, .g = 53, .b = 204 });
        const expected = "58;2;12;53;204";

        var buf: [32]u8 = undefined;
        const actual = try normal.printAsArg(&buf, .underline);

        try std.testing.expectEqualStrings(expected, actual);
    }

    pub const Thickness = enum(u2) {
        pub const reset = CSI ++ "22m";

        inherit,
        default,
        bold,
        dim,

        pub fn diff(self: Thickness, other: Thickness) Thickness {
            return if (self == other) .inherit else other;
        }

        pub const MAX_NEEDED_BUF_SPACE = 2;

        pub fn arg(self: Thickness) []const u8 {
            return switch (self) {
                .inherit => "",
                .default => "22",
                .bold => "1",
                .dim => "2",
            };
        }

        pub fn print(self: Thickness, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            if (self == .inherit) {
                return;
            }

            try writer.writeAll(CSI);
            try writer.writeAll(self.arg());
            try writer.writeByte('m');
        }
    };

    pub const Attributes = packed struct(u12) {
        pub const italic_reset = CSI ++ "23m";

        pub const blink_reset = CSI ++ "25m";
        pub const rapid_blink_reset = CSI ++ "26m";
        pub const reverse_reset = CSI ++ "27m";
        pub const hidden_reset = CSI ++ "28m";
        pub const strikethrough_reset = CSI ++ "29m";

        pub const inherit = Attributes{
            .italic = .inherit,

            .blink = .inherit,
            .rapid_blink = .inherit,
            .reverse = .inherit,
            .hidden = .inherit,
            .strikethrough = .inherit,
        };

        pub const Map = std.StaticStringMap(u8).initComptime(.{
            // 1 -> Bold (Thickness)
            // 2 -> Dim  (Thickness)
            .{ "italic", '3' },
            // 4 -> Underline
            .{ "blink", '5' },
            .{ "rapid_blink", '6' },
            .{ "reverse", '7' },
            .{ "hidden", '8' },
            .{ "strikethrough", '9' },
        });

        italic: TriState = .unset,

        blink: TriState = .unset,
        rapid_blink: TriState = .unset,
        reverse: TriState = .unset,
        hidden: TriState = .unset,
        strikethrough: TriState = .unset,

        pub fn eql(self: Attributes, other: Attributes) bool {
            return @backingInt(self) == @backingInt(other);
        }

        pub fn diff(self: Attributes, other: Attributes) Attributes {
            if (self.eql(.inherit)) {
                return other;
            }

            if (other.eql(.inherit)) {
                return .inherit;
            }

            var result = Attributes{};

            inline for (@typeInfo(Attributes).@"struct".field_names) |field_name| {
                const result_field = &@field(result, field_name);
                const self_field = &@field(self, field_name);
                const other_field = &@field(other, field_name);

                if (self_field.* == other_field.*) {
                    result_field.* = .inherit;
                } else {
                    result_field.* = other_field.*;
                }
            }

            return result;
        }

        pub const MAX_NEEDED_PRINT_SPACE = blk: {
            const n_fields = @typeInfo(Attributes).@"struct".field_names.len;
            break :blk n_fields * 2 + n_fields - 1;
        };

        pub fn printAsArg(self: Attributes, buf: []u8) PrintError![]u8 {
            var i: usize = 0;
            var sep = ListSeparator.init(";");

            inline for (@typeInfo(Attributes).@"struct".field_names) |field_name| {
                const attr_id = comptime Map.get(field_name).?;

                switch (@field(self, field_name)) {
                    .inherit => {},
                    .unset => {
                        i += try sep.writeToBuf(buf[i..]);
                        if (buf.len < i + 1) {
                            return PrintError.NoSpaceLeft;
                        }

                        buf[i] = '2';
                        buf[i + 1] = attr_id;
                        i += 2;
                    },
                    .set => {
                        i += try sep.writeToBuf(buf[i..]);
                        if (buf.len < i) {
                            return PrintError.NoSpaceLeft;
                        }

                        buf[i] = attr_id;
                        i += 1;
                    },
                }
            }

            return buf[0..i];
        }

        pub fn print(self: Attributes, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            if (self.eql(.inherit)) {
                return;
            }

            try writer.writeAll(CSI);

            var buf: [MAX_NEEDED_PRINT_SPACE]u8 = undefined;
            try writer.writeAll(self.printAsArg(&buf) catch unreachable);

            try writer.writeByte('m');
        }

        const TriState = enum(u2) {
            inherit = 0,
            unset = 1,
            set = 2,
        };
    };

    test "Attributes: unset" {
        const attributes = Attributes{
            .italic = .set,

            .blink = .set,
            .rapid_blink = .set,
            .reverse = .set,
            .hidden = .set,
            .strikethrough = .set,
        };
        const expected = "3;5;6;7;8;9";

        var buf: [32]u8 = undefined;
        const actual = try attributes.printAsArg(&buf);

        try std.testing.expectEqualStrings(expected, actual);
    }

    test "Attributes: set" {
        const attributes = Attributes{
            .italic = .unset,

            .blink = .unset,
            .rapid_blink = .unset,
            .reverse = .unset,
            .hidden = .unset,
            .strikethrough = .unset,
        };
        const expected = "23;25;26;27;28;29";

        var buf: [32]u8 = undefined;
        const actual = try attributes.printAsArg(&buf);

        try std.testing.expectEqualStrings(expected, actual);
    }

    pub const Underline = packed struct(u29) {
        // NOTE: this could be 'CSI 4:0m' but is not as widely supported
        pub const reset = CSI ++ "24m";

        pub const inherit = Underline{
            .color = .inherit,
            .style = .inherit,
        };

        style: UnderlineStyle = .none,
        color: Color = .normal(.default),

        pub fn eql(self: Underline, other: Underline) bool {
            return @backingInt(self) == @backingInt(other);
        }

        pub fn diff(self: Underline, other: Underline) Underline {
            return Underline{
                .style = if (self.style == other.style) .inherit else other.style,
                .color = self.color.diff(other.color),
            };
        }

        pub const MAX_NEEDED_BUF_SPACE = UnderlineStyle.MAX_NEEDED_BUF_SPACE + 1 + Color.MAX_NEEDED_BUF_SPACE;

        pub fn printAsArg(self: Underline, buf: []u8) PrintError![]const u8 {
            var i: usize = 0;

            if (self.style != .inherit) {
                const style = self.style.arg();
                i += style.len;
                if (buf.len < i) {
                    return PrintError.NoSpaceLeft;
                }
                @memcpy(buf[0..i], style);

                if (!self.color.eql(.inherit)) {
                    if (buf.len <= i) {
                        return PrintError.NoSpaceLeft;
                    }
                    buf[i] = ';';
                    i += 1;
                }
            }

            i += (try self.color.printAsArg(buf[i..], .underline)).len;

            return buf[0..i];
        }

        pub fn print(self: Underline, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            if (self.eql(.inherit)) {
                return;
            }

            try writer.writeAll(CSI);

            var buf: [MAX_NEEDED_BUF_SPACE]u8 = undefined;
            try writer.writeAll(self.printAsArg(&buf) catch unreachable);

            try writer.writeByte('m');
        }

        pub const UnderlineStyle = enum(u3) {
            inherit,
            none,
            single,
            double,
            curly,
            dotted,
            dashed,

            pub const MAX_NEEDED_BUF_SPACE = 3;

            pub fn arg(self: UnderlineStyle) []const u8 {
                return switch (self) {
                    .inherit => "",
                    .none => "24",
                    .single => "4",
                    .double => "4:2",
                    .curly => "4:3",
                    .dotted => "4:4",
                    .dashed => "4:5",
                };
            }

            pub fn print(self: UnderlineStyle, writer: *std.Io.Writer) std.Io.Writer.Error!void {
                if (self == .inherit) {
                    return;
                }

                try writer.writeAll(CSI);
                try writer.writeAll(self.arg());
                try writer.writeByte('m');
            }
        };
    };

    test Underline {
        const underline = Underline{
            .style = .single,
            .color = .bit8(45),
        };
        const expected = "4;58;5;45";

        var buf: [64]u8 = undefined;
        const actual = try underline.printAsArg(&buf);

        try std.testing.expectEqualStrings(expected, actual);
    }
};

test "Styling: diff" {
    const a: Styling = .{
        .fg = .normal(.blue),
        .attrs = .{
            .blink = .set,
            .strikethrough = .set,
        },
        .thickness = .bold,
    };
    const b: Styling = .{
        .fg = .normal(.blue),
        .bg = .rgb(.{ .r = 12, .b = 23, .g = 45 }),
        .attrs = .{
            .blink = .inherit,
            .reverse = .set,
        },
        .underline = .{ .style = .dashed },
    };

    const expected: Styling = .{
        .fg = .inherit,
        .bg = .rgb(.{ .r = 12, .b = 23, .g = 45 }),
        .attrs = .{
            .italic = .inherit,
            .blink = .inherit,
            .rapid_blink = .inherit,
            .reverse = .set,
            .hidden = .inherit,
            .strikethrough = .unset,
        },
        .underline = .{ .color = .inherit, .style = .dashed },
    };
    const expected_seqence: []const u8 = CSI ++ "48;2;12;45;23;22;7;29m" ++ CSI ++ "4m" ++ CSI ++ "4:5m";

    const actual = a.diff(&b);
    var actual_allocating_writer = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer actual_allocating_writer.deinit();
    try actual.print(&actual_allocating_writer.writer);
    const actual_seqence: []const u8 = actual_allocating_writer.written();

    try std.testing.expectEqualDeep(expected, actual);
    try std.testing.expectEqualStrings(expected_seqence, actual_seqence);
}
