shader_type canvas_item;
uniform bool blue = true;
void fragment() {
    if (blue && COLOR.r > COLOR.g * 1.35 && COLOR.r > COLOR.b * 1.35) {
        COLOR.rgb = COLOR.bgr;
    }
}
