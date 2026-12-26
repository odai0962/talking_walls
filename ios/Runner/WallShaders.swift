// انكتب لحاله بـ tools/make_ios_shaders.py من assets/shaders. ما تعدّل عليه هون.

enum WallShaders {
  static let figureVertex = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct FigureV
    {
        float4x4 u_Mvp;
        float4x4 headRot;
        float4 size;
        float4 u_Move;
        float4 neck;
        float4 u_Seen;
    };

    struct figure_vertex_main_out
    {
        float2 v_Uv [[user(locn0)]];
        float3 v_Fill [[user(locn1)]];
        float v_Shade [[user(locn2)]];
        float4 gl_Position [[position]];
    };

    struct figure_vertex_main_in
    {
        float2 a_Uv [[attribute(0)]];
        float4 a_Shape [[attribute(1)]];
        float2 a_Fill [[attribute(2)]];
    };

    vertex figure_vertex_main_out figure_vertex_main(figure_vertex_main_in in [[stage_in]], constant FigureV& _25 [[buffer(0)]])
    {
        figure_vertex_main_out out = {};
        float3 _40 = float3((in.a_Uv.x - 0.5) * _25.size.x, 0.0, (in.a_Uv.y - 0.5) * _25.size.y);
        out.v_Uv = in.a_Uv;
        float2 _72 = smoothstep(_25.u_Seen.xy, _25.u_Seen.xy + float2(0.119999997317790985107421875), in.a_Uv) * (float2(1.0) - smoothstep(_25.u_Seen.zw - float2(0.119999997317790985107421875), _25.u_Seen.zw, in.a_Uv));
        float _79 = _72.x * _72.y;
        float3 _312;
        if (_25.u_Move.z > 0.5)
        {
            float _102 = 1.0 - in.a_Shape.y;
            float3 _305 = _40;
            _305.y = (((in.a_Shape.x * _25.size.z) * _25.u_Move.x) * (1.0 + (_25.u_Move.y * _102))) * _79;
            float3 _138 = mix(_305, (float3x3(_25.headRot[0].xyz, _25.headRot[1].xyz, _25.headRot[2].xyz) * (_305 - _25.neck.xyz)) + _25.neck.xyz, float3(in.a_Shape.y * _79));
            out.v_Fill = float3(0.0);
            out.v_Shade = 1.0 + (((in.a_Shape.w * _25.u_Move.w) * _25.u_Move.x) * _79);
            float3 _313;
            if (_25.size.w > 0.0)
            {
                float _179 = ((_102 * smoothstep(0.07999999821186065673828125, 0.4000000059604644775390625, in.a_Shape.x)) * _25.u_Move.x) * _79;
                float _196 = ((11.0 * in.a_Uv.x) + (6.0 * in.a_Uv.y)) - _25.neck.w;
                float _215 = ((17.0 * in.a_Uv.x) - (9.0 * in.a_Uv.y)) - (2.0 * _25.neck.w);
                float3 _308 = _138;
                _308.y = _138.y + ((_25.size.w * _179) * (sin(_196) + (0.3499999940395355224609375 * sin(_215))));
                float _246 = cos(_196);
                _308.x = _138.x + (((0.4000000059604644775390625 * _25.size.w) * _179) * _246);
                out.v_Shade += ((0.070000000298023223876953125 * _179) * (_246 + (0.3499999940395355224609375 * cos(_215))));
                _313 = _308;
            }
            else
            {
                _313 = _138;
            }
            _312 = _313;
        }
        else
        {
            out.v_Fill = float3(in.a_Fill, smoothstep(0.0599999986588954925537109375, 0.2199999988079071044921875, in.a_Shape.x) * _79);
            out.v_Shade = 1.0 - (((in.a_Shape.z * 0.4199999868869781494140625) * _25.u_Move.x) * _79);
            _312 = _40;
        }
        out.gl_Position = _25.u_Mvp * float4(_312, 1.0);
        return out;
    }
    """

  static let figureFragment = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct FigureF
    {
        float4x4 u_MvpF;
        float4x4 ndcToUv;
        float4 sizeF;
        float4 u_MoveF;
        float4 u_Eyes[2];
        float4 u_Mouth;
        float4 u_Tilt;
        float4 u_Face;
        float4 u_Glint;
        float4 u_Iris[2];
    };

    constant bool _6027 = {};

    struct figure_fragment_main_out
    {
        float4 o_Color [[color(0)]];
    };

    struct figure_fragment_main_in
    {
        float2 v_Uv [[user(locn0)]];
        float3 v_Fill [[user(locn1)]];
        float v_Shade [[user(locn2)]];
    };

    fragment figure_fragment_main_out figure_fragment_main(figure_fragment_main_in in [[stage_in]], constant FigureF& _191 [[buffer(0)]], texture2d<float> u_CamY [[texture(0)]], texture2d<float> u_CamC [[texture(1)]], texture2d<float> u_Mask [[texture(2)]], sampler u_CamYSmplr [[sampler(0)]], sampler u_CamCSmplr [[sampler(1)]], sampler u_MaskSmplr [[sampler(2)]])
    {
        figure_fragment_main_out out = {};
        do
        {
            float2 _1687 = dfdx(in.v_Uv);
            float2 _1690 = dfdy(in.v_Uv);
            float4 _1695 = u_Mask.sample(u_MaskSmplr, in.v_Uv);
            float _1697 = 2.0 * _1695.x;
            if (_191.u_MoveF.z < 0.5)
            {
                float4 _1866 = _191.u_MvpF * float4((in.v_Uv.x - 0.5) * _191.sizeF.x, 0.0, (in.v_Uv.y - 0.5) * _191.sizeF.y, 1.0);
                float3x3 _1875 = float3x3(_191.ndcToUv[0].xyz, _191.ndcToUv[1].xyz, _191.ndcToUv[2].xyz);
                float2 _1893 = float2(1.0) - abs(float2(1.0) - abs((_1875 * float3(_1866.xy / float2(_1866.w), 1.0)).xy));
                float4 _1902 = u_CamY.sample(u_CamYSmplr, _1893);
                float _1903 = _1902.x;
                float4 _1906 = u_CamC.sample(u_CamCSmplr, _1893);
                float2 _1909 = _1906.xy - float2(0.5);
                float _1912 = _1909.y;
                float _1917 = _1909.x;
                float3 _1932 = fast::clamp(float3(_1903 + (1.401999950408935546875 * _1912), (_1903 - (0.3441359996795654296875 * _1917)) - (0.71413600444793701171875 * _1912), _1903 + (1.77199995517730712890625 * _1917)), float3(0.0), float3(1.0));
                float _1716 = fast::min(_1697, 1.0) * in.v_Fill.z;
                float3 _6293;
                if (_1716 > 0.0)
                {
                    float2 _1725 = in.v_Uv + in.v_Fill.xy;
                    float4 _1953 = _191.u_MvpF * float4((_1725.x - 0.5) * _191.sizeF.x, 0.0, (_1725.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _1980 = float2(1.0) - abs(float2(1.0) - abs((_1875 * float3(_1953.xy / float2(_1953.w), 1.0)).xy));
                    float4 _1989 = u_CamY.sample(u_CamYSmplr, _1980);
                    float _1990 = _1989.x;
                    float2 _1996 = u_CamC.sample(u_CamCSmplr, _1980).xy - float2(0.5);
                    float _1999 = _1996.y;
                    float _2004 = _1996.x;
                    _6293 = mix(_1932, fast::clamp(float3(_1990 + (1.401999950408935546875 * _1999), (_1990 - (0.3441359996795654296875 * _2004)) - (0.71413600444793701171875 * _1999), _1990 + (1.77199995517730712890625 * _2004)), float3(0.0), float3(1.0)), float3(_1716));
                }
                else
                {
                    _6293 = _1932;
                }
                out.o_Color = float4(_6293 * in.v_Shade, 1.0);
                break;
            }
            float _1750 = mix(1.0, fast::max(_1697 - 1.0, 0.0), smoothstep(0.0, 0.119999997317790985107421875, _191.u_MoveF.x));
            if (_1750 < 0.0040000001899898052215576171875)
            {
                discard_fragment();
            }
            float _2028;
            bool _6023;
            do
            {
                _2028 = _191.u_Face.x;
                bool _2029 = _2028 > 0.0;
                bool _2047;
                if (!_2029)
                {
                    bool _2034 = _191.u_Iris[0].z > 0.0;
                    bool _2045;
                    if (_2034)
                    {
                        _2045 = (abs(_191.u_Face.y) + abs(_191.u_Face.z)) > 0.001000000047497451305389404296875;
                    }
                    else
                    {
                        _2045 = _2034;
                    }
                    _2047 = _2045;
                }
                else
                {
                    _2047 = _2029;
                }
                if (_2047)
                {
                    bool _6019;
                    bool _6024;
                    int _6018 = 0;
                    for (;;)
                    {
                        if (_6018 < 2)
                        {
                            if (all(abs(in.v_Uv - _191.u_Eyes[_6018].xy) < (float2(0.5, 1.2000000476837158203125) * _191.u_Eyes[_6018].zw)))
                            {
                                _6024 = true;
                                _6019 = true;
                                break;
                            }
                            _6018++;
                            continue;
                        }
                        else
                        {
                            _6024 = _6027;
                            _6019 = false;
                            break;
                        }
                    }
                    if (_6019)
                    {
                        _6023 = _6024;
                        break;
                    }
                }
                float2 _2091 = (in.v_Uv - _191.u_Mouth.xy) - float2(0.0, _191.u_Tilt.z * (in.v_Uv.x - _191.u_Mouth.x));
                bool _2094 = _191.u_Face.w > 0.00999999977648258209228515625;
                bool _2108;
                if (_2094)
                {
                    _2108 = abs(_2091.x) < ((0.5 * _191.u_Mouth.z) * (1.0 + _191.u_Glint.w));
                }
                else
                {
                    _2108 = _2094;
                }
                bool _2126;
                if (_2108)
                {
                    _2126 = abs(_2091.y) < ((1.2999999523162841796875 * _191.u_Mouth.w) + (abs(_191.u_Tilt.w) * (1.0 + _191.u_Glint.w)));
                }
                else
                {
                    _2126 = _2108;
                }
                _6023 = _2126;
                break;
            } while(false);
            int _1761 = _6023 ? 4 : 1;
            float3 _6030;
            float2 _6031;
            _6031 = select(float2(0.125, 0.375), float2(0.0), bool2(_1761 == 1));
            _6030 = float3(0.0);
            float3 _1796;
            float2 _1802;
            for (int _6029 = 0; _6029 < _1761; _6031 = _1802, _6030 = _1796, _6029++)
            {
                float2 _1792 = (in.v_Uv + (_1687 * _6031.x)) + (_1690 * _6031.y);
                float2 _6034;
                float _6045;
                float4 _6067;
                float2 _6081;
                float _6096;
                float _6111;
                float _6128;
                float _6147;
                _6147 = 0.0;
                _6128 = 0.0;
                _6111 = 0.0;
                _6096 = 0.0;
                _6081 = _1792;
                _6067 = float4(0.0);
                _6045 = 1.0;
                _6034 = _1792;
                float2 _6294;
                float _6299;
                float4 _6303;
                float2 _6312;
                float _6321;
                float _6330;
                float _6338;
                float _6345;
                for (int _6032 = 0; _6032 < 2; _6147 = _6345, _6128 = _6338, _6111 = _6330, _6096 = _6321, _6081 = _6312, _6067 = _6303, _6045 = _6299, _6034 = _6294, _6032++)
                {
                    if (_191.u_Eyes[_6032].z <= 0.0)
                    {
                        _6345 = _6147;
                        _6338 = _6128;
                        _6330 = _6111;
                        _6321 = _6096;
                        _6312 = _6081;
                        _6303 = _6067;
                        _6299 = _6045;
                        _6294 = _6034;
                        continue;
                    }
                    bool _2219 = _6032 == 0;
                    float _6274;
                    if (_2219)
                    {
                        _6274 = _191.u_Tilt.x;
                    }
                    else
                    {
                        _6274 = _191.u_Tilt.y;
                    }
                    float _2730;
                    float _2738;
                    bool _2230 = _191.u_Iris[_6032].z > 0.0;
                    float4 _6276;
                    do
                    {
                        float4 _2728 = float4(_6034, 0.0, 1.0);
                        _2730 = _191.u_Eyes[_6032].z;
                        float _2731 = _2730 * 0.5;
                        float _2734 = _191.u_Eyes[_6032].w * 0.5;
                        _2738 = _191.u_Eyes[_6032].x;
                        float _2739 = _6034.x - _2738;
                        float _2741 = _2739 / _2731;
                        if (abs(_2741) >= 1.0)
                        {
                            _6276 = _2728;
                            break;
                        }
                        float _2760 = (_6034.y - (_6274 * _2739)) - _191.u_Eyes[_6032].y;
                        float _2764 = 1.0 - (_2741 * _2741);
                        float _2765 = sqrt(_2764);
                        float _2769 = (_191.u_Eyes[_6032].w * (-0.425000011920928955078125)) * _2765;
                        float _2775 = _2769 - ((_191.u_Eyes[_6032].w * 0.625) * _2765);
                        float _2778 = _2734 * _2765;
                        float _2783 = mix(_2769, _2778, _2028);
                        if ((_2760 <= _2775) || (_2760 >= _2778))
                        {
                            _6276 = _2728;
                            break;
                        }
                        if (_2760 < _2783)
                        {
                            float _2801 = (_191.u_Eyes[_6032].w * 0.20999999344348907470703125) * _2765;
                            float _2804 = _2783 - _2760;
                            float _2815 = fast::clamp((_2760 - _2775) / fast::max((_2783 - _2801) - _2775, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                            float _6275;
                            if (_2804 < _2801)
                            {
                                _6275 = _2769 - _2804;
                            }
                            else
                            {
                                _6275 = mix(_2775, _2769 - _2801, _2815);
                            }
                            float _2843 = (_2028 * smoothstep(0.0, 0.25, _2815)) * smoothstep(_2801 * 0.60000002384185791015625, _2801 * 1.39999997615814208984375, _2804);
                            _6276 = float4(_6034.x, (_6034.y + _6275) - _2760, ((0.039999999105930328369140625 * _2730) * _2843) * _2028, 1.0 + (((0.1599999964237213134765625 * _2843) * _2765) * sin(3.1415927410125732421875 * _2815)));
                            break;
                        }
                        float _2873 = _2760 / _2734;
                        float _2882 = fast::clamp(_2764 - (_2873 * _2873), 0.0, 1.0);
                        float _2898 = 1.0 - ((0.300000011920928955078125 * _2028) * (1.0 - smoothstep(0.0, _191.u_Eyes[_6032].w * 0.17499999701976776123046875, _2760 - _2783)));
                        if (_2230)
                        {
                            _6276 = float4(_6034, 0.0, _2898);
                            break;
                        }
                        _6276 = float4(_6034 - (float2((_191.u_Face.y * 0.17000000178813934326171875) * _2731, (_191.u_Face.z * 0.119999997317790985107421875) * _2734) * (_2882 * (2.0 - _2882))), 0.0, _2898);
                        break;
                    } while(false);
                    bool _2258;
                    if (_2230)
                    {
                        _2258 = all(abs(_6276.xy - _191.u_Eyes[_6032].xy) < (_191.u_Eyes[_6032].zw * 0.699999988079071044921875));
                    }
                    else
                    {
                        _2258 = _2230;
                    }
                    float4 _6305;
                    float2 _6314;
                    if (_2258)
                    {
                        float _2942 = 0.5 * _191.u_Iris[_6032].z;
                        float _2948 = 0.5 * _2730;
                        float _2974 = _191.u_Face.y * ((_191.u_Face.y < 0.0) ? fast::max((_191.u_Iris[_6032].x - _2942) - (_2738 - _2948), 0.0) : fast::max((_2738 + _2948) - (_191.u_Iris[_6032].x + _2942), 0.0));
                        float _2980 = (_191.u_Face.z * 0.07999999821186065673828125) * _191.u_Iris[_6032].w;
                        float2 _3008 = _191.u_Iris[_6032].zw * 0.5;
                        float2 _3009 = abs((_6276.xy - float2(_2974, _2980)) - _191.u_Iris[_6032].xy) / _3008;
                        float2 _3012 = _3009 * _3009;
                        float _3017 = 1.0 - smoothstep(0.75, 1.25, dot(_3012, _3012));
                        float2 _3029 = abs(_6276.xy - _191.u_Iris[_6032].xy) / _3008;
                        float2 _3032 = _3029 * _3029;
                        float _2275 = _191.u_Iris[_6032].x - (0.5 * _191.u_Iris[_6032].z);
                        _6314 = float2(_2275 - (0.64999997615814208984375 * abs(_6276.x - _2275)), _6276.y);
                        _6305 = float4(_2974, _2980, _3017, fast::max((1.0 - smoothstep(0.75, 1.25, dot(_3032, _3032))) - _3017, 0.0));
                    }
                    else
                    {
                        _6314 = _6081;
                        _6305 = _6067;
                    }
                    bool _2294 = _6276.z > 0.0;
                    float _6331;
                    float _6339;
                    float _6346;
                    if (_2294)
                    {
                        float _6287;
                        if (_2219)
                        {
                            _6287 = _191.u_Tilt.x;
                        }
                        else
                        {
                            _6287 = _191.u_Tilt.y;
                        }
                        _6346 = _6276.z / ((0.039999999105930328369140625 * _191.u_Eyes[_6032].z) * fast::max(_2028, 0.001000000047497451305389404296875));
                        _6339 = ((_191.u_Glint.z > 0.0) ? _191.u_Glint.z : 1.35000002384185791015625) * _191.u_Eyes[_6032].w;
                        _6331 = _6287;
                    }
                    else
                    {
                        _6346 = _6147;
                        _6339 = _6128;
                        _6331 = _6111;
                    }
                    _6345 = _6346;
                    _6338 = _6339;
                    _6330 = _6331;
                    _6321 = _2294 ? _6276.z : _6096;
                    _6312 = _6314;
                    _6303 = _6305;
                    _6299 = _6045 * _6276.w;
                    _6294 = _6276.xy;
                }
                bool _2339 = _191.u_Mouth.z > 0.0;
                bool _2345;
                if (_2339)
                {
                    _2345 = _191.u_Glint.w > 0.5;
                }
                else
                {
                    _2345 = _2339;
                }
                float2 _6061;
                float _6159;
                float _6176;
                float _6190;
                if (_2345)
                {
                    float3 _6055;
                    do
                    {
                        float _3063 = _6034.x - _191.u_Mouth.x;
                        float _3067 = _3063 / (0.5 * _191.u_Mouth.z);
                        float _3080 = (_191.u_Tilt.z * _3063) + ((_191.u_Tilt.w * _3067) * _3067);
                        float _3087 = (_6034.y - _3080) - _191.u_Mouth.y;
                        float _3089 = 1.7000000476837158203125 * _191.u_Mouth.w;
                        float _3096 = fast::max((2.2999999523162841796875 * _191.u_Mouth.w) - _3080, 0.800000011920928955078125 * _191.u_Mouth.w);
                        bool _3099 = abs(_3067) >= 2.0;
                        bool _3107;
                        if (!_3099)
                        {
                            _3107 = _3087 < (_191.u_Mouth.w * (-1.7000000476837158203125));
                        }
                        else
                        {
                            _3107 = _3099;
                        }
                        if (_3107 || (_3087 > _3096))
                        {
                            _6055 = float3(_6034, 1.0);
                            break;
                        }
                        float _3122 = fast::max(0.0, 1.0 - (_3067 * _3067));
                        float _3138 = (((1.14999997615814208984375 * _191.u_Face.w) * _191.u_Mouth.w) * _3122) * sqrt(_3122);
                        float _3145 = ((0.800000011920928955078125 * _191.u_Face.w) * _191.u_Mouth.w) * (0.5 * (1.0 + cos(_3067 * 1.57079637050628662109375)));
                        float _3148 = _3138 - _3145;
                        float _3152 = -_3145;
                        float _6050;
                        if (_3087 < _3152)
                        {
                            _6050 = (_191.u_Mouth.w * (-1.7000000476837158203125)) + (((_3087 + _3089) * _3089) / fast::max(_3089 - _3145, 9.9999999747524270787835121154785e-07));
                        }
                        else
                        {
                            float _6051;
                            if (_3087 < _3148)
                            {
                                _6051 = _3148 - _3087;
                            }
                            else
                            {
                                float _3189 = 1.0 - fast::clamp((_3087 - _3148) / fast::max(_3096 - _3148, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                                _6051 = _3087 - ((_3148 * _3189) * _3189);
                            }
                            _6050 = _6051;
                        }
                        float _6052;
                        if (_3087 >= _3152)
                        {
                            _6052 = 1.0 - ((0.699999988079071044921875 * fast::min(1.0, _3138 / (0.5 * _191.u_Mouth.w))) * (1.0 - smoothstep(0.100000001490116119384765625, 1.0, (_3087 + _3145) / fast::max(_3138 + (0.119999997317790985107421875 * _191.u_Mouth.w), 9.9999999747524270787835121154785e-07))));
                        }
                        else
                        {
                            _6052 = 1.0;
                        }
                        _6055 = float3(_6034.x, (_6034.y + _6050) - _3087, _6052);
                        break;
                    } while(false);
                    _6190 = _6045 * _6055.z;
                    _6176 = 0.0;
                    _6159 = 0.0;
                    _6061 = _6055.xy;
                }
                else
                {
                    float2 _6062;
                    float _6167;
                    float _6184;
                    float _6191;
                    if (_2339)
                    {
                        float4 _6038;
                        float _6039;
                        do
                        {
                            float _3268 = 1.60000002384185791015625 * _191.u_Mouth.w;
                            float _3270 = 5.0 * _191.u_Mouth.w;
                            float _3275 = _6034.x - _191.u_Mouth.x;
                            float _3277 = _3275 / (_191.u_Mouth.z * 0.5);
                            float _3296 = ((_6034.y - (_191.u_Tilt.z * _3275)) - ((_191.u_Tilt.w * _3277) * _3277)) - _191.u_Mouth.y;
                            bool _3299 = abs(_3277) >= 1.5;
                            bool _3307;
                            if (!_3299)
                            {
                                _3307 = _3296 < (_191.u_Mouth.w * (-1.60000002384185791015625));
                            }
                            else
                            {
                                _3307 = _3299;
                            }
                            if (_3307 || (_3296 > _3270))
                            {
                                _6039 = 1.0;
                                _6038 = float4(_6034, 0.0, 0.0);
                                break;
                            }
                            float _3322 = fast::max(0.0, 1.0 - (_3277 * _3277));
                            float _3334 = (_191.u_Face.w * _191.u_Mouth.w) * _3322;
                            float _3336 = 0.14000000059604644775390625 * _3334;
                            float _3342 = 0.5 * fast::min(1.0, (5.0 * _3334) / _191.u_Mouth.w);
                            float _3345 = _3334 * (-0.14000000059604644775390625);
                            if ((_3296 >= _3345) && (_3296 < _3334))
                            {
                                float _3354 = _3296 + _3336;
                                float _3357 = _3334 - _3296;
                                float _3362 = _3334 + _3336;
                                float _3364 = fast::min(0.449999988079071044921875 * _191.u_Mouth.w, 0.699999988079071044921875 * _3362);
                                float _6037;
                                if (_3354 < (0.4000000059604644775390625 * _3357))
                                {
                                    _6037 = -_3354;
                                }
                                else
                                {
                                    _6037 = _3357;
                                }
                                _6039 = 1.0 - _3342;
                                _6038 = float4(_6034.x, (_6034.y + _6037) - _3296, fast::min(smoothstep(0.0, 0.300000011920928955078125 * _3364, _3354), smoothstep(0.0, _3364, _3357)), (smoothstep(0.3499999940395355224609375, 0.800000011920928955078125, _3354 / fast::max(_3362, 9.9999999747524270787835121154785e-07)) * smoothstep(0.0, 0.449999988079071044921875, _3322 - 0.3499999940395355224609375)) * fast::min(1.0, (1.39999997615814208984375 * _3334) / _191.u_Mouth.w));
                                break;
                            }
                            bool _3416 = _3296 < 0.0;
                            float _6035;
                            if (_3416)
                            {
                                _6035 = _3345 - _3296;
                            }
                            else
                            {
                                _6035 = _3296 - _3334;
                            }
                            float _6036;
                            if (_3416)
                            {
                                _6036 = (_191.u_Mouth.w * (-1.60000002384185791015625)) + (((_3296 + _3268) * _3268) / fast::max(_3268 - _3336, 9.9999999747524270787835121154785e-07));
                            }
                            else
                            {
                                float _3462 = fast::clamp((_3296 - _3334) / fast::max(_3270 - _3334, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                                float _3475 = 1.0 - _3462;
                                _6036 = fast::max(_3296 - ((((mix(_3322, (1.0 + cos(_3277 * 2.094395160675048828125)) * 0.425000011920928955078125, smoothstep(0.0, 0.3499999940395355224609375, _3462)) * _191.u_Face.w) * _191.u_Mouth.w) * _3475) * _3475), 0.0);
                            }
                            _6039 = 1.0 - (_3342 * (1.0 - smoothstep(0.0, 0.319999992847442626953125 * _191.u_Mouth.w, _6035)));
                            _6038 = float4(_6034.x, (_6034.y + _6036) - _3296, 0.0, 0.0);
                            break;
                        } while(false);
                        _6191 = _6045 * _6039;
                        _6184 = _6038.w;
                        _6167 = _6038.z;
                        _6062 = _6038.xy;
                    }
                    else
                    {
                        _6191 = _6045;
                        _6184 = 0.0;
                        _6167 = 0.0;
                        _6062 = _6034;
                    }
                    _6190 = _6191;
                    _6176 = _6184;
                    _6159 = _6167;
                    _6061 = _6062;
                }
                float4 _3516 = _191.u_MvpF * float4((_6061.x - 0.5) * _191.sizeF.x, 0.0, (_6061.y - 0.5) * _191.sizeF.y, 1.0);
                float3x3 _3525 = float3x3(_191.ndcToUv[0].xyz, _191.ndcToUv[1].xyz, _191.ndcToUv[2].xyz);
                float2 _3543 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_3516.xy / float2(_3516.w), 1.0)).xy));
                float4 _3552 = u_CamY.sample(u_CamYSmplr, _3543);
                float _3553 = _3552.x;
                float4 _3556 = u_CamC.sample(u_CamCSmplr, _3543);
                float2 _3559 = _3556.xy - float2(0.5);
                float _3562 = _3559.y;
                float _3567 = _3559.x;
                float3 _3582 = fast::clamp(float3(_3553 + (1.401999950408935546875 * _3562), (_3553 - (0.3441359996795654296875 * _3567)) - (0.71413600444793701171875 * _3562), _3553 + (1.77199995517730712890625 * _3567)), float3(0.0), float3(1.0));
                float3 _6121;
                if ((_6067.z + _6067.w) > 0.0)
                {
                    float2 _2406 = _6061 - _6067.xy;
                    float4 _3603 = _191.u_MvpF * float4((_2406.x - 0.5) * _191.sizeF.x, 0.0, (_2406.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3630 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_3603.xy / float2(_3603.w), 1.0)).xy));
                    float4 _3639 = u_CamY.sample(u_CamYSmplr, _3630);
                    float _3640 = _3639.x;
                    float2 _3646 = u_CamC.sample(u_CamCSmplr, _3630).xy - float2(0.5);
                    float _3649 = _3646.y;
                    float _3654 = _3646.x;
                    float4 _3690 = _191.u_MvpF * float4((_6081.x - 0.5) * _191.sizeF.x, 0.0, (_6081.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3717 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_3690.xy / float2(_3690.w), 1.0)).xy));
                    float4 _3726 = u_CamY.sample(u_CamYSmplr, _3717);
                    float _3727 = _3726.x;
                    float2 _3733 = u_CamC.sample(u_CamCSmplr, _3717).xy - float2(0.5);
                    float _3736 = _3733.y;
                    float _3741 = _3733.x;
                    _6121 = ((_3582 * ((1.0 - _6067.z) - _6067.w)) + (fast::clamp(float3(_3640 + (1.401999950408935546875 * _3649), (_3640 - (0.3441359996795654296875 * _3654)) - (0.71413600444793701171875 * _3649), _3640 + (1.77199995517730712890625 * _3654)), float3(0.0), float3(1.0)) * _6067.z)) + (fast::clamp(float3(_3727 + (1.401999950408935546875 * _3736), (_3727 - (0.3441359996795654296875 * _3741)) - (0.71413600444793701171875 * _3736), _3727 + (1.77199995517730712890625 * _3741)), float3(0.0), float3(1.0)) * _6067.w);
                }
                else
                {
                    _6121 = _3582;
                }
                float3 _6171;
                if (_6096 > 0.0)
                {
                    float2 _2426 = float2(_6096, _6096 * _6111);
                    float2 _2430 = _2426 * 2.0;
                    float2 _2431 = _6061 - _2430;
                    float4 _3777 = _191.u_MvpF * float4((_2431.x - 0.5) * _191.sizeF.x, 0.0, (_2431.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3804 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_3777.xy / float2(_3777.w), 1.0)).xy));
                    float4 _3813 = u_CamY.sample(u_CamYSmplr, _3804);
                    float _3814 = _3813.x;
                    float2 _3820 = u_CamC.sample(u_CamCSmplr, _3804).xy - float2(0.5);
                    float _3823 = _3820.y;
                    float _3828 = _3820.x;
                    float2 _2436 = _6061 - _2426;
                    float4 _3864 = _191.u_MvpF * float4((_2436.x - 0.5) * _191.sizeF.x, 0.0, (_2436.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3891 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_3864.xy / float2(_3864.w), 1.0)).xy));
                    float4 _3900 = u_CamY.sample(u_CamYSmplr, _3891);
                    float _3901 = _3900.x;
                    float2 _3907 = u_CamC.sample(u_CamCSmplr, _3891).xy - float2(0.5);
                    float _3910 = _3907.y;
                    float _3915 = _3907.x;
                    float2 _2441 = _6061 + _2426;
                    float4 _3951 = _191.u_MvpF * float4((_2441.x - 0.5) * _191.sizeF.x, 0.0, (_2441.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3978 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_3951.xy / float2(_3951.w), 1.0)).xy));
                    float4 _3987 = u_CamY.sample(u_CamYSmplr, _3978);
                    float _3988 = _3987.x;
                    float2 _3994 = u_CamC.sample(u_CamCSmplr, _3978).xy - float2(0.5);
                    float _3997 = _3994.y;
                    float _4002 = _3994.x;
                    float2 _2447 = _6061 + _2430;
                    float4 _4038 = _191.u_MvpF * float4((_2447.x - 0.5) * _191.sizeF.x, 0.0, (_2447.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4065 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4038.xy / float2(_4038.w), 1.0)).xy));
                    float4 _4074 = u_CamY.sample(u_CamYSmplr, _4065);
                    float _4075 = _4074.x;
                    float4 _4078 = u_CamC.sample(u_CamCSmplr, _4065);
                    float2 _4081 = _4078.xy - float2(0.5);
                    float _4084 = _4081.y;
                    float _4089 = _4081.x;
                    float3 _2450 = ((((_6121 + fast::clamp(float3(_3814 + (1.401999950408935546875 * _3823), (_3814 - (0.3441359996795654296875 * _3828)) - (0.71413600444793701171875 * _3823), _3814 + (1.77199995517730712890625 * _3828)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3901 + (1.401999950408935546875 * _3910), (_3901 - (0.3441359996795654296875 * _3915)) - (0.71413600444793701171875 * _3910), _3901 + (1.77199995517730712890625 * _3915)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3988 + (1.401999950408935546875 * _3997), (_3988 - (0.3441359996795654296875 * _4002)) - (0.71413600444793701171875 * _3997), _3988 + (1.77199995517730712890625 * _4002)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4075 + (1.401999950408935546875 * _4084), (_4075 - (0.3441359996795654296875 * _4089)) - (0.71413600444793701171875 * _4084), _4075 + (1.77199995517730712890625 * _4089)), float3(0.0), float3(1.0))) * 0.20000000298023223876953125;
                    bool _2452 = _6128 > 0.0;
                    bool _2458;
                    if (_2452)
                    {
                        _2458 = _191.u_Glint.z > 0.0;
                    }
                    else
                    {
                        _2458 = _2452;
                    }
                    float3 _6172;
                    if (_2458)
                    {
                        float2 _2464 = _1792 + float2(0.0, _6128);
                        float4 _4125 = _191.u_MvpF * float4((_2464.x - 0.5) * _191.sizeF.x, 0.0, (_2464.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _4152 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4125.xy / float2(_4125.w), 1.0)).xy));
                        float4 _4161 = u_CamY.sample(u_CamYSmplr, _4152);
                        float _4162 = _4161.x;
                        float2 _4168 = u_CamC.sample(u_CamCSmplr, _4152).xy - float2(0.5);
                        float _4171 = _4168.y;
                        float _4176 = _4168.x;
                        _6172 = mix(_2450, fast::clamp(float3(_4162 + (1.401999950408935546875 * _4171), (_4162 - (0.3441359996795654296875 * _4176)) - (0.71413600444793701171875 * _4171), _4162 + (1.77199995517730712890625 * _4176)), float3(0.0), float3(1.0)) * 0.7799999713897705078125, float3(_6147));
                    }
                    else
                    {
                        float3 _6173;
                        if (_2452)
                        {
                            float2 _2477 = _1792 + float2(0.0, _6128);
                            float2 _2480 = float2(0.300000011920928955078125 * _6096, 0.0);
                            float4 _4212 = _191.u_MvpF * float4((_2477.x - 0.5) * _191.sizeF.x, 0.0, (_2477.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4239 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4212.xy / float2(_4212.w), 1.0)).xy));
                            float4 _4248 = u_CamY.sample(u_CamYSmplr, _4239);
                            float _4249 = _4248.x;
                            float2 _4255 = u_CamC.sample(u_CamCSmplr, _4239).xy - float2(0.5);
                            float _4258 = _4255.y;
                            float _4263 = _4255.x;
                            float2 _2485 = _2477 - _2480;
                            float4 _4299 = _191.u_MvpF * float4((_2485.x - 0.5) * _191.sizeF.x, 0.0, (_2485.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4326 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4299.xy / float2(_4299.w), 1.0)).xy));
                            float4 _4335 = u_CamY.sample(u_CamYSmplr, _4326);
                            float _4336 = _4335.x;
                            float2 _4342 = u_CamC.sample(u_CamCSmplr, _4326).xy - float2(0.5);
                            float _4345 = _4342.y;
                            float _4350 = _4342.x;
                            float2 _2489 = _2477 + _2480;
                            float4 _4386 = _191.u_MvpF * float4((_2489.x - 0.5) * _191.sizeF.x, 0.0, (_2489.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4413 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4386.xy / float2(_4386.w), 1.0)).xy));
                            float4 _4422 = u_CamY.sample(u_CamYSmplr, _4413);
                            float _4423 = _4422.x;
                            float2 _4429 = u_CamC.sample(u_CamCSmplr, _4413).xy - float2(0.5);
                            float _4432 = _4429.y;
                            float _4437 = _4429.x;
                            float2 _2494 = _2480.yx;
                            float2 _2495 = _2477 - _2494;
                            float4 _4473 = _191.u_MvpF * float4((_2495.x - 0.5) * _191.sizeF.x, 0.0, (_2495.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4500 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4473.xy / float2(_4473.w), 1.0)).xy));
                            float4 _4509 = u_CamY.sample(u_CamYSmplr, _4500);
                            float _4510 = _4509.x;
                            float2 _4516 = u_CamC.sample(u_CamCSmplr, _4500).xy - float2(0.5);
                            float _4519 = _4516.y;
                            float _4524 = _4516.x;
                            float2 _2501 = _2477 + _2494;
                            float4 _4560 = _191.u_MvpF * float4((_2501.x - 0.5) * _191.sizeF.x, 0.0, (_2501.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4587 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4560.xy / float2(_4560.w), 1.0)).xy));
                            float4 _4596 = u_CamY.sample(u_CamYSmplr, _4587);
                            float _4597 = _4596.x;
                            float2 _4603 = u_CamC.sample(u_CamCSmplr, _4587).xy - float2(0.5);
                            float _4606 = _4603.y;
                            float _4611 = _4603.x;
                            float3 _2507 = _2450 + (fast::clamp(float3(_4249 + (1.401999950408935546875 * _4258), (_4249 - (0.3441359996795654296875 * _4263)) - (0.71413600444793701171875 * _4258), _4249 + (1.77199995517730712890625 * _4263)), float3(0.0), float3(1.0)) - ((((fast::clamp(float3(_4336 + (1.401999950408935546875 * _4345), (_4336 - (0.3441359996795654296875 * _4350)) - (0.71413600444793701171875 * _4345), _4336 + (1.77199995517730712890625 * _4350)), float3(0.0), float3(1.0)) + fast::clamp(float3(_4423 + (1.401999950408935546875 * _4432), (_4423 - (0.3441359996795654296875 * _4437)) - (0.71413600444793701171875 * _4432), _4423 + (1.77199995517730712890625 * _4437)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4510 + (1.401999950408935546875 * _4519), (_4510 - (0.3441359996795654296875 * _4524)) - (0.71413600444793701171875 * _4519), _4510 + (1.77199995517730712890625 * _4524)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4597 + (1.401999950408935546875 * _4606), (_4597 - (0.3441359996795654296875 * _4611)) - (0.71413600444793701171875 * _4606), _4597 + (1.77199995517730712890625 * _4611)), float3(0.0), float3(1.0))) * 0.25));
                            _6173 = fast::max(_2507, float3(0.0));
                        }
                        else
                        {
                            _6173 = _2450;
                        }
                        _6172 = _6173;
                    }
                    _6171 = _6172;
                }
                else
                {
                    _6171 = _6121;
                }
                float3 _6200;
                if (_6159 > 0.0)
                {
                    float _2519 = 0.070000000298023223876953125 * _191.u_Mouth.z;
                    float2 _2526 = float2(_2519, _2519 * _191.u_Tilt.z);
                    float4 _4647 = _191.u_MvpF * float4((_191.u_Mouth.x - 0.5) * _191.sizeF.x, 0.0, (_191.u_Mouth.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4674 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4647.xy / float2(_4647.w), 1.0)).xy));
                    float4 _4683 = u_CamY.sample(u_CamYSmplr, _4674);
                    float _4684 = _4683.x;
                    float2 _4690 = u_CamC.sample(u_CamCSmplr, _4674).xy - float2(0.5);
                    float _4693 = _4690.y;
                    float _4698 = _4690.x;
                    float2 _2535 = _2526 * 2.0;
                    float2 _2536 = _191.u_Mouth.xy - _2535;
                    float4 _4734 = _191.u_MvpF * float4((_2536.x - 0.5) * _191.sizeF.x, 0.0, (_2536.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4761 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4734.xy / float2(_4734.w), 1.0)).xy));
                    float4 _4770 = u_CamY.sample(u_CamYSmplr, _4761);
                    float _4771 = _4770.x;
                    float2 _4777 = u_CamC.sample(u_CamCSmplr, _4761).xy - float2(0.5);
                    float _4780 = _4777.y;
                    float _4785 = _4777.x;
                    float2 _2543 = _191.u_Mouth.xy - _2526;
                    float4 _4821 = _191.u_MvpF * float4((_2543.x - 0.5) * _191.sizeF.x, 0.0, (_2543.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4848 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4821.xy / float2(_4821.w), 1.0)).xy));
                    float4 _4857 = u_CamY.sample(u_CamYSmplr, _4848);
                    float _4858 = _4857.x;
                    float2 _4864 = u_CamC.sample(u_CamCSmplr, _4848).xy - float2(0.5);
                    float _4867 = _4864.y;
                    float _4872 = _4864.x;
                    float2 _2550 = _191.u_Mouth.xy + _2526;
                    float4 _4908 = _191.u_MvpF * float4((_2550.x - 0.5) * _191.sizeF.x, 0.0, (_2550.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4935 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4908.xy / float2(_4908.w), 1.0)).xy));
                    float4 _4944 = u_CamY.sample(u_CamYSmplr, _4935);
                    float _4945 = _4944.x;
                    float2 _4951 = u_CamC.sample(u_CamCSmplr, _4935).xy - float2(0.5);
                    float _4954 = _4951.y;
                    float _4959 = _4951.x;
                    float2 _2558 = _191.u_Mouth.xy + _2535;
                    float4 _4995 = _191.u_MvpF * float4((_2558.x - 0.5) * _191.sizeF.x, 0.0, (_2558.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5022 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_4995.xy / float2(_4995.w), 1.0)).xy));
                    float4 _5031 = u_CamY.sample(u_CamYSmplr, _5022);
                    float _5032 = _5031.x;
                    float2 _5038 = u_CamC.sample(u_CamCSmplr, _5022).xy - float2(0.5);
                    float _5041 = _5038.y;
                    float _5046 = _5038.x;
                    float3 _2561 = ((((fast::clamp(float3(_4684 + (1.401999950408935546875 * _4693), (_4684 - (0.3441359996795654296875 * _4698)) - (0.71413600444793701171875 * _4693), _4684 + (1.77199995517730712890625 * _4698)), float3(0.0), float3(1.0)) + fast::clamp(float3(_4771 + (1.401999950408935546875 * _4780), (_4771 - (0.3441359996795654296875 * _4785)) - (0.71413600444793701171875 * _4780), _4771 + (1.77199995517730712890625 * _4785)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4858 + (1.401999950408935546875 * _4867), (_4858 - (0.3441359996795654296875 * _4872)) - (0.71413600444793701171875 * _4867), _4858 + (1.77199995517730712890625 * _4872)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4945 + (1.401999950408935546875 * _4954), (_4945 - (0.3441359996795654296875 * _4959)) - (0.71413600444793701171875 * _4954), _4945 + (1.77199995517730712890625 * _4959)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5032 + (1.401999950408935546875 * _5041), (_5032 - (0.3441359996795654296875 * _5046)) - (0.71413600444793701171875 * _5041), _5032 + (1.77199995517730712890625 * _5046)), float3(0.0), float3(1.0))) * 0.20000000298023223876953125;
                    float2 _2569 = _191.u_Mouth.xy + float2(0.0, 0.449999988079071044921875 * _191.u_Mouth.w);
                    float2 _2573 = _2569 - _2535;
                    float4 _5082 = _191.u_MvpF * float4((_2573.x - 0.5) * _191.sizeF.x, 0.0, (_2573.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5109 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_5082.xy / float2(_5082.w), 1.0)).xy));
                    float4 _5118 = u_CamY.sample(u_CamYSmplr, _5109);
                    float _5119 = _5118.x;
                    float2 _5125 = u_CamC.sample(u_CamCSmplr, _5109).xy - float2(0.5);
                    float _5128 = _5125.y;
                    float _5133 = _5125.x;
                    float2 _2577 = _2569 - _2526;
                    float4 _5169 = _191.u_MvpF * float4((_2577.x - 0.5) * _191.sizeF.x, 0.0, (_2577.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5196 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_5169.xy / float2(_5169.w), 1.0)).xy));
                    float4 _5205 = u_CamY.sample(u_CamYSmplr, _5196);
                    float _5206 = _5205.x;
                    float2 _5212 = u_CamC.sample(u_CamCSmplr, _5196).xy - float2(0.5);
                    float _5215 = _5212.y;
                    float _5220 = _5212.x;
                    float2 _2582 = _2569 + _2526;
                    float4 _5256 = _191.u_MvpF * float4((_2582.x - 0.5) * _191.sizeF.x, 0.0, (_2582.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5283 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_5256.xy / float2(_5256.w), 1.0)).xy));
                    float4 _5292 = u_CamY.sample(u_CamYSmplr, _5283);
                    float _5293 = _5292.x;
                    float2 _5299 = u_CamC.sample(u_CamCSmplr, _5283).xy - float2(0.5);
                    float _5302 = _5299.y;
                    float _5307 = _5299.x;
                    float2 _2588 = _2569 + _2535;
                    float4 _5343 = _191.u_MvpF * float4((_2588.x - 0.5) * _191.sizeF.x, 0.0, (_2588.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5370 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_5343.xy / float2(_5343.w), 1.0)).xy));
                    float4 _5379 = u_CamY.sample(u_CamYSmplr, _5370);
                    float _5380 = _5379.x;
                    float2 _5386 = u_CamC.sample(u_CamCSmplr, _5370).xy - float2(0.5);
                    float _5389 = _5386.y;
                    float _5394 = _5386.x;
                    float3 _2591 = (((fast::clamp(float3(_5119 + (1.401999950408935546875 * _5128), (_5119 - (0.3441359996795654296875 * _5133)) - (0.71413600444793701171875 * _5128), _5119 + (1.77199995517730712890625 * _5133)), float3(0.0), float3(1.0)) + fast::clamp(float3(_5206 + (1.401999950408935546875 * _5215), (_5206 - (0.3441359996795654296875 * _5220)) - (0.71413600444793701171875 * _5215), _5206 + (1.77199995517730712890625 * _5220)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5293 + (1.401999950408935546875 * _5302), (_5293 - (0.3441359996795654296875 * _5307)) - (0.71413600444793701171875 * _5302), _5293 + (1.77199995517730712890625 * _5307)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5380 + (1.401999950408935546875 * _5389), (_5380 - (0.3441359996795654296875 * _5394)) - (0.71413600444793701171875 * _5389), _5380 + (1.77199995517730712890625 * _5394)), float3(0.0), float3(1.0))) * 0.25;
                    _6200 = mix(_6171, mix(fast::min(_2561 * 0.699999988079071044921875, _2591 * 0.319999992847442626953125), _2591 * 0.4199999868869781494140625, float3(0.5 * _6176)) / float3(fast::max(_6190, 0.300000011920928955078125)), float3(_6159));
                }
                else
                {
                    _6200 = _6171;
                }
                float3 _6201;
                if (_191.u_Glint.x > 0.0)
                {
                    float _2633 = length((_1792 - _191.u_Mouth.xy) * float2(1.0, _191.sizeF.y / _191.sizeF.x)) / fast::max(_191.u_Mouth.z, 9.9999997473787516355514526367188e-05);
                    float _2641 = 0.5 + (0.5 * cos((2.2000000476837158203125 * _2633) - _191.u_Glint.y));
                    float _2653 = _2641 * (((_2641 * _2641) * smoothstep(0.5, 0.89999997615814208984375, _2633)) * (1.0 - smoothstep(1.60000002384185791015625, 3.599999904632568359375, _2633)));
                    float3 _6202;
                    if (_2653 > 0.00999999977648258209228515625)
                    {
                        float2 _2660 = float2(0.119999997317790985107421875 * _191.u_Mouth.z, 0.0);
                        float2 _2663 = _6061 - _2660;
                        float4 _5430 = _191.u_MvpF * float4((_2663.x - 0.5) * _191.sizeF.x, 0.0, (_2663.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _5457 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_5430.xy / float2(_5430.w), 1.0)).xy));
                        float4 _5466 = u_CamY.sample(u_CamYSmplr, _5457);
                        float _5467 = _5466.x;
                        float2 _5473 = u_CamC.sample(u_CamCSmplr, _5457).xy - float2(0.5);
                        float _5476 = _5473.y;
                        float _5481 = _5473.x;
                        float2 _2667 = _6061 + _2660;
                        float4 _5517 = _191.u_MvpF * float4((_2667.x - 0.5) * _191.sizeF.x, 0.0, (_2667.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _5544 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_5517.xy / float2(_5517.w), 1.0)).xy));
                        float4 _5553 = u_CamY.sample(u_CamYSmplr, _5544);
                        float _5554 = _5553.x;
                        float2 _5560 = u_CamC.sample(u_CamCSmplr, _5544).xy - float2(0.5);
                        float _5563 = _5560.y;
                        float _5568 = _5560.x;
                        float2 _2672 = _2660.yx;
                        float2 _2673 = _6061 - _2672;
                        float4 _5604 = _191.u_MvpF * float4((_2673.x - 0.5) * _191.sizeF.x, 0.0, (_2673.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _5631 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_5604.xy / float2(_5604.w), 1.0)).xy));
                        float4 _5640 = u_CamY.sample(u_CamYSmplr, _5631);
                        float _5641 = _5640.x;
                        float2 _5647 = u_CamC.sample(u_CamCSmplr, _5631).xy - float2(0.5);
                        float _5650 = _5647.y;
                        float _5655 = _5647.x;
                        float2 _2679 = _6061 + _2672;
                        float4 _5691 = _191.u_MvpF * float4((_2679.x - 0.5) * _191.sizeF.x, 0.0, (_2679.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _5718 = float2(1.0) - abs(float2(1.0) - abs((_3525 * float3(_5691.xy / float2(_5691.w), 1.0)).xy));
                        float4 _5727 = u_CamY.sample(u_CamYSmplr, _5718);
                        float _5728 = _5727.x;
                        float2 _5734 = u_CamC.sample(u_CamCSmplr, _5718).xy - float2(0.5);
                        float _5737 = _5734.y;
                        float _5742 = _5734.x;
                        float3 _2695 = _6200 * (1.0 + ((_191.u_Glint.x * _2653) * smoothstep(0.0199999995529651641845703125, 0.20000000298023223876953125, dot(_6200 - ((((fast::clamp(float3(_5467 + (1.401999950408935546875 * _5476), (_5467 - (0.3441359996795654296875 * _5481)) - (0.71413600444793701171875 * _5476), _5467 + (1.77199995517730712890625 * _5481)), float3(0.0), float3(1.0)) + fast::clamp(float3(_5554 + (1.401999950408935546875 * _5563), (_5554 - (0.3441359996795654296875 * _5568)) - (0.71413600444793701171875 * _5563), _5554 + (1.77199995517730712890625 * _5568)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5641 + (1.401999950408935546875 * _5650), (_5641 - (0.3441359996795654296875 * _5655)) - (0.71413600444793701171875 * _5650), _5641 + (1.77199995517730712890625 * _5655)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5728 + (1.401999950408935546875 * _5737), (_5728 - (0.3441359996795654296875 * _5742)) - (0.71413600444793701171875 * _5737), _5728 + (1.77199995517730712890625 * _5742)), float3(0.0), float3(1.0))) * 0.25), float3(0.33329999446868896484375)))));
                        _6202 = _2695;
                    }
                    else
                    {
                        _6202 = _6200;
                    }
                    _6201 = _6202;
                }
                else
                {
                    _6201 = _6200;
                }
                _1796 = _6030 + (_6201 * _6190);
                _1802 = float2(-_6031.y, _6031.x);
            }
            out.o_Color = float4(((_6030 / float3(float(_1761))) * in.v_Shade) * _1750, _1750);
            break;
        } while(false);
        return out;
    }
    """

  static let cameraVertex = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct camera_vertex_main_out
    {
        float2 v_Ndc [[user(locn0)]];
        float4 gl_Position [[position]];
    };

    struct camera_vertex_main_in
    {
        float2 a_Pos [[attribute(0)]];
    };

    vertex camera_vertex_main_out camera_vertex_main(camera_vertex_main_in in [[stage_in]])
    {
        camera_vertex_main_out out = {};
        out.v_Ndc = in.a_Pos;
        out.gl_Position = float4(in.a_Pos, 0.0, 1.0);
        return out;
    }
    """

  static let cameraFragment = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct CameraF
    {
        float4x4 ndcToUv;
    };

    struct camera_fragment_main_out
    {
        float4 o_Color [[color(0)]];
    };

    struct camera_fragment_main_in
    {
        float2 v_Ndc [[user(locn0)]];
    };

    fragment camera_fragment_main_out camera_fragment_main(camera_fragment_main_in in [[stage_in]], constant CameraF& _74 [[buffer(0)]], texture2d<float> u_CamY [[texture(0)]], texture2d<float> u_CamC [[texture(1)]], sampler u_CamYSmplr [[sampler(0)]], sampler u_CamCSmplr [[sampler(1)]])
    {
        camera_fragment_main_out out = {};
        float2 _96 = (float3x3(_74.ndcToUv[0].xyz, _74.ndcToUv[1].xyz, _74.ndcToUv[2].xyz) * float3(in.v_Ndc, 1.0)).xy;
        float4 _109 = u_CamY.sample(u_CamYSmplr, _96);
        float _110 = _109.x;
        float2 _116 = u_CamC.sample(u_CamCSmplr, _96).xy - float2(0.5);
        float _119 = _116.y;
        float _124 = _116.x;
        out.o_Color = float4(fast::clamp(float3(_110 + (1.401999950408935546875 * _119), (_110 - (0.3441359996795654296875 * _124)) - (0.71413600444793701171875 * _119), _110 + (1.77199995517730712890625 * _124)), float3(0.0), float3(1.0)), 1.0);
        return out;
    }
    """

  static let stickerVertex = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct StickerV
    {
        float4x4 u_Mvp;
        float4 look;
    };

    struct sticker_vertex_main_out
    {
        float2 v_Uv [[user(locn0)]];
        float4 gl_Position [[position]];
    };

    struct sticker_vertex_main_in
    {
        float2 a_Pos [[attribute(0)]];
    };

    vertex sticker_vertex_main_out sticker_vertex_main(sticker_vertex_main_in in [[stage_in]], constant StickerV& _26 [[buffer(0)]])
    {
        sticker_vertex_main_out out = {};
        out.v_Uv = float2(mix(in.a_Pos.x, 1.0 - in.a_Pos.x, _26.look.y), in.a_Pos.y);
        out.gl_Position = _26.u_Mvp * float4(in.a_Pos.x - 0.5, 0.0, in.a_Pos.y - 0.5, 1.0);
        return out;
    }
    """

  static let stickerFragment = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct StickerF
    {
        float4 look;
    };

    struct sticker_fragment_main_out
    {
        float4 o_Color [[color(0)]];
    };

    struct sticker_fragment_main_in
    {
        float2 v_Uv [[user(locn0)]];
    };

    fragment sticker_fragment_main_out sticker_fragment_main(sticker_fragment_main_in in [[stage_in]], constant StickerF& _23 [[buffer(0)]], texture2d<float> u_Tex [[texture(0)]], sampler u_TexSmplr [[sampler(0)]])
    {
        sticker_fragment_main_out out = {};
        out.o_Color = u_Tex.sample(u_TexSmplr, in.v_Uv) * _23.look.x;
        return out;
    }
    """

  static let statueVertex = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct StatueV
    {
        float4x4 u_Mvp;
        float4 u_Parent[36];
        float4 u_Turn[12];
        float4 u_Pivot[12];
        float4 u_Pass;
    };

    struct statue_vertex_main_out
    {
        float3 v_Pos [[user(locn0)]];
        float3 v_Rest [[user(locn1)]];
        float3 v_Normal [[user(locn2)]];
        float4 v_Color [[user(locn3)]];
        float v_Moved [[user(locn4)]];
        float3 v_From [[user(locn5)]];
        float4 v_Now [[user(locn6)]];
        float4 gl_Position [[position]];
    };

    struct statue_vertex_main_in
    {
        float3 a_Pos [[attribute(0)]];
        float4 a_Normal [[attribute(1)]];
        float4 a_Color [[attribute(2)]];
        float4 a_Rig [[attribute(3)]];
    };

    vertex statue_vertex_main_out statue_vertex_main(statue_vertex_main_in in [[stage_in]], constant StatueV& _48 [[buffer(0)]], uint gl_VertexIndex [[vertex_id]])
    {
        statue_vertex_main_out out = {};
        do
        {
            if (_48.u_Pass.x > 1.5)
            {
                out.v_Normal = float3(0.0);
                out.v_Rest = float3(0.0);
                out.v_Pos = float3(0.0);
                out.v_Color = float4(0.0);
                out.v_Moved = 0.0;
                out.v_From = float3(0.0);
                out.v_Now = float4(0.0);
                out.gl_Position = float4((int(gl_VertexIndex) == 1) ? 3.0 : (-1.0), (int(gl_VertexIndex) == 2) ? 3.0 : (-1.0), 0.0, 1.0);
                break;
            }
            int _106 = int((in.a_Rig.x * 255.0) + 0.5);
            float _118 = length(_48.u_Turn[_106].xyz);
            float4 _351;
            if (_118 > 9.9999999747524270787835121154785e-07)
            {
                float _130 = in.a_Rig.y * precise::atan2(_118, _48.u_Turn[_106].w);
                _351 = float4(_48.u_Turn[_106].xyz * (sin(_130) / _118), cos(_130));
            }
            else
            {
                _351 = float4(0.0, 0.0, 0.0, 1.0);
            }
            float3 _155 = in.a_Pos - _48.u_Pivot[_106].xyz;
            float3 _317 = cross(_351.xyz, _155) * 2.0;
            float4 _163 = float4((_155 + (_317 * _351.w)) + cross(_351.xyz, _317), 1.0);
            float3 _336 = cross(_351.xyz, in.a_Normal.xyz) * 2.0;
            float3 _347 = (in.a_Normal.xyz + (_336 * _351.w)) + cross(_351.xyz, _336);
            int _174 = 3 * _106;
            int _180 = _174 + 1;
            int _186 = _174 + 2;
            float _192 = dot(_48.u_Parent[_174], _163);
            float _195 = dot(_48.u_Parent[_180], _163);
            float _198 = dot(_48.u_Parent[_186], _163);
            float3 _199 = float3(_192, _195, _198);
            float _354;
            if ((_106 == 5) || (_106 == 10))
            {
                _354 = in.a_Rig.y;
            }
            else
            {
                float _353;
                if ((_106 == 6) || (_106 == 11))
                {
                    _353 = 1.0;
                }
                else
                {
                    float _352;
                    if ((_106 == 2) || (_106 == 7))
                    {
                        _352 = in.a_Rig.y - 1.0;
                    }
                    else
                    {
                        _352 = 0.0;
                    }
                    _353 = _352;
                }
                _354 = _353;
            }
            out.v_Now = float4(_192, _195, _198, _354);
            out.v_Moved = length(_199 - in.a_Pos);
            out.v_Pos = in.a_Pos;
            out.v_Rest = in.a_Normal.xyz;
            out.v_Normal = float3(dot(_48.u_Parent[_174].xyz, _347), dot(_48.u_Parent[_180].xyz, _347), dot(_48.u_Parent[_186].xyz, _347));
            out.v_Color = float4(in.a_Color.xyz, in.a_Normal.w);
            out.v_From = float3(floor((in.a_Rig.zw * 255.0) - float2(127.5)) * 0.00200000009499490261077880859375, in.a_Color.w);
            out.gl_Position = _48.u_Mvp * float4(select(_199, in.a_Pos, bool3(_48.u_Pass.x > 0.5)), 1.0);
            break;
        } while(false);
        return out;
    }
    """

  static let statueFragment = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct StatueF
    {
        float4x4 u_MvpF;
        float4x4 ndcToUv;
        float4 u_RowF;
        float4 u_Eye;
        float4 u_Px;
        float4 u_Gain;
        float4 u_Tint;
        float4 u_FaceAt[4];
        float4 u_Mouth;
        float4 u_Eyes[2];
        float4 u_Now;
    };

    struct statue_fragment_main_out
    {
        float4 o_Color [[color(0)]];
    };

    struct statue_fragment_main_in
    {
        float3 v_Pos [[user(locn0)]];
        float3 v_Rest [[user(locn1)]];
        float3 v_Normal [[user(locn2)]];
        float4 v_Color [[user(locn3)]];
        float v_Moved [[user(locn4)]];
        float3 v_From [[user(locn5)]];
        float4 v_Now [[user(locn6)]];
    };

    fragment statue_fragment_main_out statue_fragment_main(statue_fragment_main_in in [[stage_in]], constant StatueF& _123 [[buffer(0)]], texture2d<float> u_CamY [[texture(0)]], texture2d<float> u_CamC [[texture(1)]], texture2d<float> u_RestTex [[texture(2)]], texture2d<float> u_Filled [[texture(3)]], texture2d<float> u_Lighter [[texture(4)]], texture2d<float> u_Tone [[texture(5)]], sampler u_CamYSmplr [[sampler(0)]], sampler u_CamCSmplr [[sampler(1)]], sampler u_RestTexSmplr [[sampler(2)]], sampler u_FilledSmplr [[sampler(3)]], sampler u_LighterSmplr [[sampler(4)]], sampler u_ToneSmplr [[sampler(5)]], float4 gl_FragCoord [[position]])
    {
        statue_fragment_main_out out = {};
        do
        {
            float2 _861 = gl_FragCoord.xy * _123.u_Px.xy;
            float2 _1507 = float2(_861.x, 1.0 - _861.y);
            if (_123.u_Eye.w > 0.5)
            {
                float _2891;
                _2891 = 0.0;
                for (int _2890 = 0; _2890 < 12; )
                {
                    float _885 = float(_2890) * 0.52359879016876220703125;
                    float2 _895 = float2(cos(_885), sin(_885)) * _123.u_Px.zw;
                    float2 _899 = _1507 + _895;
                    float2 _908 = _1507 + (_895 * 0.5);
                    _2891 += (u_RestTex.sample(u_RestTexSmplr, float2(_899.x, 1.0 - _899.y)).z + u_RestTex.sample(u_RestTexSmplr, float2(_908.x, 1.0 - _908.y)).z);
                    _2890++;
                    continue;
                }
                float2 _1549 = (float3x3(_123.ndcToUv[0].xyz, _123.ndcToUv[1].xyz, _123.ndcToUv[2].xyz) * float3((_1507 * 2.0) - float2(1.0), 1.0)).xy;
                float4 _1557 = u_CamY.sample(u_CamYSmplr, _1549);
                float _1558 = _1557.x;
                float2 _1564 = u_CamC.sample(u_CamCSmplr, _1549).xy - float2(0.5);
                float _1567 = _1564.y;
                float _1572 = _1564.x;
                out.o_Color = float4(mix(fast::clamp(float3(_1558 + (1.401999950408935546875 * _1567), (_1558 - (0.3441359996795654296875 * _1572)) - (0.71413600444793701171875 * _1567), _1558 + (1.77199995517730712890625 * _1572)), float3(0.0), float3(1.0)), u_Filled.sample(u_FilledSmplr, _861).xyz, float3(fast::clamp((_2891 * 0.20000000298023223876953125) + u_RestTex.sample(u_RestTexSmplr, _861).z, 0.0, 1.0))), 1.0);
                break;
            }
            float3 _956 = fast::normalize(in.v_Rest);
            float3 _960 = fast::normalize(in.v_Normal);
            bool _972 = in.v_Color.w > 0.5;
            bool _982;
            if (_972)
            {
                _982 = dot(_956, _123.u_FaceAt[3].xyz) > 0.100000001490116119384765625;
            }
            else
            {
                _982 = _972;
            }
            bool _2837;
            float3 _2847;
            float _2865;
            if (_982)
            {
                float3 _990 = in.v_Pos - _123.u_FaceAt[0].xyz;
                float _996 = dot(_990, _123.u_FaceAt[1].xyz);
                float _1001 = dot(_990, _123.u_FaceAt[2].xyz);
                float2 _1002 = float2(_996, _1001);
                float2 _2816;
                float _2822;
                if (_123.u_Now.x != _123.u_Now.z)
                {
                    float2 _2817;
                    float _2824;
                    _2824 = 1.0;
                    _2817 = _1002;
                    float2 _1029;
                    float _1033;
                    for (int _2815 = 0; _2815 < 2; _2824 = _1033, _2817 = _1029, _2815++)
                    {
                        float3 _2885;
                        do
                        {
                            float _1620 = 0.5 * _123.u_Eyes[_2815].w;
                            float _1627 = (_2817.x - _123.u_Eyes[_2815].x) / (0.5 * _123.u_Eyes[_2815].z);
                            float _1632 = _2817.y - _123.u_Eyes[_2815].y;
                            bool _1635 = abs(_1627) >= 1.0;
                            bool _1644;
                            if (!_1635)
                            {
                                _1644 = abs(_1632) > (_123.u_Eyes[_2815].w * 1.5);
                            }
                            else
                            {
                                _1644 = _1635;
                            }
                            if (_1644)
                            {
                                _2885 = float3(_2817, 1.0);
                                break;
                            }
                            float _1653 = _1627 * _1627;
                            float _1655 = sqrt(1.0 - _1653);
                            float _1659 = (_123.u_Eyes[_2815].w * (-0.5)) * _1655;
                            float _1662 = _1620 * _1655;
                            if (_123.u_Now.z < 0.5)
                            {
                                float _1671 = mix(_1659, _1662, _123.u_Now.x);
                                if ((_1632 < _1659) || (_1632 > _1671))
                                {
                                    _2885 = float3(_2817, 1.0);
                                    break;
                                }
                                float _1692 = (_1632 - _1659) / fast::max(_1671 - _1659, 9.9999999747524270787835121154785e-07);
                                _2885 = float3(_2817.x, (_123.u_Eyes[_2815].y + _1659) - (((_123.u_Eyes[_2815].w * 0.550000011920928955078125) * _1655) * (1.0 - _1692)), (1.0 + ((0.2199999988079071044921875 * _123.u_Now.x) * sin(3.1415927410125732421875 * fast::min(_1692, 0.959999978542327880859375)))) - (0.300000011920928955078125 * smoothstep(0.85000002384185791015625, 1.0, _1692)));
                                break;
                            }
                            float _1724 = 1.0 - _123.u_Now.x;
                            float _1728 = mix(_1662, _1659, _1724);
                            float _1732 = _1659 - _1620;
                            if ((_1632 < _1732) || (_1632 > _1662))
                            {
                                _2885 = float3(_2817, 1.0);
                                break;
                            }
                            if (_1632 < _1728)
                            {
                                float _1759 = ((_1632 - _1659) + _1620) / fast::max((_1728 - _1659) + _1620, 9.9999999747524270787835121154785e-07);
                                _2885 = float3(_2817.x, _123.u_Eyes[_2815].y + mix(_1732, _1662, _1759), 1.0 - ((0.3499999940395355224609375 * _1724) * smoothstep(0.800000011920928955078125, 1.0, _1759)));
                                break;
                            }
                            float _1784 = _1632 / _1620;
                            float _1789 = _1653 + (_1784 * _1784);
                            _2885 = float3(_2817, (0.519999980926513671875 + (0.4000000059604644775390625 * smoothstep(0.0, _123.u_Eyes[_2815].w * 0.25, _1632 - _1728))) * (1.0 - ((0.180000007152557373046875 * smoothstep(0.100000001490116119384765625, 0.3499999940395355224609375, _1789)) * (1.0 - smoothstep(0.3499999940395355224609375, 0.60000002384185791015625, _1789)))));
                            break;
                        } while(false);
                        _1029 = _2885.xy;
                        _1033 = _2824 * _2885.z;
                    }
                    _2822 = _2824;
                    _2816 = _2817;
                }
                else
                {
                    _2822 = 1.0;
                    _2816 = _1002;
                }
                float2 _2826;
                float _2828;
                if (_123.u_Now.y > 0.0040000001899898052215576171875)
                {
                    float3 _2819;
                    do
                    {
                        float _1839 = 1.2000000476837158203125 * _123.u_Mouth.w;
                        float _1841 = 3.400000095367431640625 * _123.u_Mouth.w;
                        float _1848 = (_2816.x - _123.u_Mouth.x) / (_123.u_Mouth.z * 0.5);
                        float _1853 = _2816.y - _123.u_Mouth.y;
                        bool _1856 = abs(_1848) >= 1.60000002384185791015625;
                        bool _1864;
                        if (!_1856)
                        {
                            _1864 = _1853 < (_123.u_Mouth.w * (-1.2000000476837158203125));
                        }
                        else
                        {
                            _1864 = _1856;
                        }
                        if (_1864 || (_1853 > _1841))
                        {
                            _2819 = float3(_2816, 0.0);
                            break;
                        }
                        float _1879 = fast::max(0.0, 1.0 - (_1848 * _1848));
                        float _1891 = (_123.u_Now.y * _123.u_Mouth.w) * _1879;
                        float _1893 = 0.1599999964237213134765625 * _1891;
                        if ((_1853 >= (_1891 * (-0.1599999964237213134765625))) && (_1853 < _1891))
                        {
                            _2819 = float3(_123.u_Mouth.xy, fast::clamp((_1853 + _1893) / fast::max(_1891 + _1893, 9.9999999747524270787835121154785e-07), 0.00999999977648258209228515625, 1.0));
                            break;
                        }
                        float _2818;
                        if (_1853 < 0.0)
                        {
                            _2818 = (_123.u_Mouth.w * (-1.2000000476837158203125)) + (((_1853 + _1839) * _1839) / fast::max(_1839 - _1893, 9.9999999747524270787835121154785e-07));
                        }
                        else
                        {
                            float _1944 = fast::clamp((_1853 - _1891) / fast::max(_1841 - _1891, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                            float _1957 = 1.0 - _1944;
                            _2818 = fast::max(_1853 - ((((mix(_1879, (1.0 + cos(_1848 * 1.9634954929351806640625)) * 0.449999988079071044921875, smoothstep(0.0, 0.3499999940395355224609375, _1944)) * _123.u_Now.y) * _123.u_Mouth.w) * _1957) * _1957), 0.0);
                        }
                        _2819 = float3(_2816.x, (_2816.y + _2818) - _1853, 0.0);
                        break;
                    } while(false);
                    float _2829;
                    if (_2819.z > 0.0)
                    {
                        _2829 = _2822 * (1.0 - ((0.60000002384185791015625 * smoothstep(0.0, 0.3499999940395355224609375, _2819.z)) * (1.0 - (0.800000011920928955078125 * smoothstep(0.60000002384185791015625, 1.0, _2819.z)))));
                    }
                    else
                    {
                        _2829 = _2822;
                    }
                    _2828 = _2829;
                    _2826 = _2819.xy;
                }
                else
                {
                    _2828 = _2822;
                    _2826 = _2816;
                }
                bool _1073 = any(_2826 != _1002) || (_2828 != 1.0);
                float3 _2848;
                if (_1073)
                {
                    _2848 = in.v_Pos + ((_123.u_FaceAt[1].xyz * (_2826.x - _996)) + (_123.u_FaceAt[2].xyz * (_2826.y - _1001)));
                }
                else
                {
                    _2848 = in.v_Pos;
                }
                _2865 = _2828;
                _2847 = _2848;
                _2837 = _1073 ? true : false;
            }
            else
            {
                _2865 = 1.0;
                _2847 = in.v_Pos;
                _2837 = false;
            }
            float3 _1105 = in.v_Color.xyz * _123.u_Tint.xyz;
            if ((in.v_Moved < 0.00120000005699694156646728515625) && (!_2837))
            {
                float3x3 _1989 = float3x3(_123.ndcToUv[0].xyz, _123.ndcToUv[1].xyz, _123.ndcToUv[2].xyz);
                float2 _1995 = (_1989 * float3((_1507 * 2.0) - float2(1.0), 1.0)).xy;
                float4 _2003 = u_CamY.sample(u_CamYSmplr, _1995);
                float _2004 = _2003.x;
                float4 _2007 = u_CamC.sample(u_CamCSmplr, _1995);
                float2 _2010 = _2007.xy - float2(0.5);
                float _2013 = _2010.y;
                float _2018 = _2010.x;
                float _1130 = dot(_123.u_RowF, float4(in.v_Pos, 1.0));
                float _2872;
                _2872 = 0.0;
                float _2091;
                for (int _2871 = 0; _2871 < 9; _2872 = _2091, _2871++)
                {
                    float _2051 = float(_2871) * 0.785398185253143310546875;
                    float2 _2882;
                    if (_2871 == 8)
                    {
                        _2882 = float2(0.0);
                    }
                    else
                    {
                        _2882 = _123.u_Px.zw * float2(cos(_2051), sin(_2051));
                    }
                    float2 _2067 = _1507 + _2882;
                    float4 _2069 = u_RestTex.sample(u_RestTexSmplr, float2(_2067.x, 1.0 - _2067.y));
                    _2091 = fast::max(_2872, (smoothstep(0.01200000010430812835693359375, 0.02999999932944774627685546875, _1130 - (16.0 * (_2069.x + (_2069.y * 0.0039215688593685626983642578125)))) * fast::max(_2069.z, 0.0)) * _2069.w);
                }
                float4 _1146 = u_Lighter.sample(u_LighterSmplr, _861);
                float3 _1147 = _1146.xyz;
                float3 _1171 = ((_1105 * fast::clamp(_123.u_Gain.x + (in.v_From.z * dot(_123.u_Gain.yzw, _956)), 0.119999997317790985107421875, 3.5)) * _1147) / fast::max(float3(1.0) - _1147, float3(0.0500000007450580596923828125));
                bool _1173 = _2872 > 0.0;
                bool _1185;
                if (_1173)
                {
                    _1185 = (abs(in.v_From.x) + abs(in.v_From.y)) > 0.0030000000260770320892333984375;
                }
                else
                {
                    _1185 = _1173;
                }
                float3 _2878;
                if (_1185)
                {
                    float4 _1203 = float4(in.v_Pos + float3(in.v_From.x, 0.0, in.v_From.y), 1.0);
                    float4 _1204 = _123.u_MvpF * _1203;
                    float2 _1211 = _1204.xy / float2(_1204.w);
                    float _1214 = _1211.x;
                    float2 _1225 = (_1211 * 0.5) + float2(0.5);
                    float _1233 = dot(_123.u_RowF, _1203);
                    float _2874;
                    _2874 = 0.0;
                    float _2170;
                    for (int _2873 = 0; _2873 < 9; _2874 = _2170, _2873++)
                    {
                        float _2130 = float(_2873) * 0.785398185253143310546875;
                        float2 _2879;
                        if (_2873 == 8)
                        {
                            _2879 = float2(0.0);
                        }
                        else
                        {
                            _2879 = _123.u_Px.zw * float2(cos(_2130), sin(_2130));
                        }
                        float2 _2146 = _1225 + _2879;
                        float4 _2148 = u_RestTex.sample(u_RestTexSmplr, float2(_2146.x, 1.0 - _2146.y));
                        _2170 = fast::max(_2874, (smoothstep(0.01200000010430812835693359375, 0.02999999932944774627685546875, _1233 - (16.0 * (_2148.x + (_2148.y * 0.0039215688593685626983642578125)))) * fast::max(_2148.z, 1.0)) * _2148.w);
                    }
                    float2 _2201 = (_1989 * float3(_1214, _1211.y, 1.0)).xy;
                    float4 _2209 = u_CamY.sample(u_CamYSmplr, _2201);
                    float _2210 = _2209.x;
                    float2 _2216 = u_CamC.sample(u_CamCSmplr, _2201).xy - float2(0.5);
                    float _2219 = _2216.y;
                    float _2224 = _2216.x;
                    _2878 = mix(_1171, fast::clamp(float3(_2210 + (1.401999950408935546875 * _2219), (_2210 - (0.3441359996795654296875 * _2224)) - (0.71413600444793701171875 * _2219), _2210 + (1.77199995517730712890625 * _2224)), float3(0.0), float3(1.0)), float3(step(fast::max(abs(_1214), abs(_1211.y)), 0.99500000476837158203125) * (1.0 - _2874)));
                }
                else
                {
                    _2878 = _1171;
                }
                out.o_Color = float4(mix(fast::clamp(float3(_2004 + (1.401999950408935546875 * _2013), (_2004 - (0.3441359996795654296875 * _2018)) - (0.71413600444793701171875 * _2013), _2004 + (1.77199995517730712890625 * _2018)), float3(0.0), float3(1.0)), _2878, float3(_2872)), 1.0);
                break;
            }
            float _1272 = dot(fast::normalize(_123.u_Eye.xyz - _2847), _956);
            float4 _1289 = float4(_2847 - ((_956 * 0.006000000052154064178466796875) * (1.0 - smoothstep(0.20000000298023223876953125, 0.60000002384185791015625, _1272))), 1.0);
            float4 _1290 = _123.u_MvpF * _1289;
            float2 _1297 = _1290.xy / float2(_1290.w);
            float _1304 = fast::max(in.v_Now.w, 0.0);
            float _1307 = smoothstep(0.00120000005699694156646728515625, mix(0.0199999995529651641845703125, 0.004999999888241291046142578125, _1304), in.v_Moved);
            float _1315 = _1297.x;
            float _1322 = mix(1.0, smoothstep(0.23999999463558197021484375, 0.519999980926513671875, _1272), _1307) * step(fast::max(abs(_1315), abs(_1297.y)), 0.99500000476837158203125);
            float _2858;
            if (_1322 > 0.0)
            {
                float2 _1330 = (_1297 * 0.5) + float2(0.5);
                float _1338 = dot(_123.u_RowF, _1289);
                float2 _1343 = _123.u_Px.xy * 1.5;
                float _2850;
                _2850 = 0.0;
                float _2297;
                for (int _2849 = 0; _2849 < 9; _2850 = _2297, _2849++)
                {
                    float _2257 = float(_2849) * 0.785398185253143310546875;
                    float2 _2868;
                    if (_2849 == 8)
                    {
                        _2868 = float2(0.0);
                    }
                    else
                    {
                        _2868 = _1343 * float2(cos(_2257), sin(_2257));
                    }
                    float2 _2273 = _1330 + _2868;
                    float4 _2275 = u_RestTex.sample(u_RestTexSmplr, float2(_2273.x, 1.0 - _2273.y));
                    _2297 = fast::max(_2850, (smoothstep(0.01200000010430812835693359375, 0.02999999932944774627685546875, _1338 - (16.0 * (_2275.x + (_2275.y * 0.0039215688593685626983642578125)))) * fast::max(_2275.z, 1.0)) * _2275.w);
                }
                _2858 = _1322 * (1.0 - _2850);
            }
            else
            {
                _2858 = _1322;
            }
            float _2321 = fast::clamp(_123.u_Gain.x + dot(_123.u_Gain.yzw, _960), 0.119999997317790985107421875, 3.5);
            float2 _2350 = (float3x3(_123.ndcToUv[0].xyz, _123.ndcToUv[1].xyz, _123.ndcToUv[2].xyz) * float3(_1315, _1297.y, 1.0)).xy;
            float4 _2358 = u_CamY.sample(u_CamYSmplr, _2350);
            float _2359 = _2358.x;
            float4 _2362 = u_CamC.sample(u_CamCSmplr, _2350);
            float2 _2365 = _2362.xy - float2(0.5);
            float _2368 = _2365.y;
            float _2373 = _2365.x;
            float3 _1370 = fast::clamp(float3(_2359 + (1.401999950408935546875 * _2368), (_2359 - (0.3441359996795654296875 * _2373)) - (0.71413600444793701171875 * _2368), _2359 + (1.77199995517730712890625 * _2373)), float3(0.0), float3(1.0)) * fast::clamp(_2321 / fast::clamp(_123.u_Gain.x + dot(_123.u_Gain.yzw, _956), 0.119999997317790985107421875, 3.5), 0.62000000476837158203125, 1.5499999523162841796875);
            float4 _1375 = u_Tone.sample(u_ToneSmplr, float2(0.5));
            float3 _1376 = _1375.xyz;
            float3 _1383 = _1376 / fast::max(float3(1.0) - _1376, float3(0.0500000007450580596923828125));
            float3 _1391 = fast::normalize(_123.u_Eye.xyz - in.v_Now.xyz);
            float3 _2400 = in.v_Pos * 95.0;
            float3 _2472 = floor(_2400);
            float3 _2475 = _2400 - _2472;
            float3 _2483 = (_2475 * _2475) * (float3(3.0) - (_2475 * 2.0));
            float3 _2853;
            _2853 = float3(0.0);
            for (int _2852 = 0; _2852 < 8; )
            {
                float3 _2500 = float3(float(_2852 & 1), float((_2852 >> 1) & 1), float((_2852 >> 2) & 1));
                float3 _2505 = fract((_2472 + _2500) * float3(0.103100001811981201171875, 0.112999998033046722412109375, 0.13770000636577606201171875));
                float3 _2514 = _2505 + float3(dot(_2505, _2505.yzx + float3(33.3300018310546875)));
                float3 _2530 = mix(float3(1.0) - _2483, _2483, _2500);
                float3 _2541 = ((((_2500 * 2.0) - float3(1.0)) * 6.0) * _2475) * (float3(1.0) - _2475);
                float _2546 = _2530.y;
                float _2549 = _2530.z;
                float _2552 = _2530.x;
                _2853 += (float3((_2541.x * _2546) * _2549, (_2552 * _2541.y) * _2549, (_2552 * _2546) * _2541.z) * (fract((_2514.x + _2514.y) * _2514.z) - 0.5));
                _2852++;
                continue;
            }
            float3 _2405 = (in.v_Pos * 240.0) + float3(7.0);
            float3 _2589 = floor(_2405);
            float3 _2592 = _2405 - _2589;
            float3 _2600 = (_2592 * _2592) * (float3(3.0) - (_2592 * 2.0));
            float3 _2855;
            _2855 = float3(0.0);
            for (int _2854 = 0; _2854 < 8; )
            {
                float3 _2617 = float3(float(_2854 & 1), float((_2854 >> 1) & 1), float((_2854 >> 2) & 1));
                float3 _2622 = fract((_2589 + _2617) * float3(0.103100001811981201171875, 0.112999998033046722412109375, 0.13770000636577606201171875));
                float3 _2631 = _2622 + float3(dot(_2622, _2622.yzx + float3(33.3300018310546875)));
                float3 _2647 = mix(float3(1.0) - _2600, _2600, _2617);
                float3 _2658 = ((((_2617 * 2.0) - float3(1.0)) * 6.0) * _2592) * (float3(1.0) - _2592);
                float _2663 = _2647.y;
                float _2666 = _2647.z;
                float _2669 = _2647.x;
                _2855 += (float3((_2658.x * _2663) * _2666, (_2669 * _2658.y) * _2666, (_2669 * _2663) * _2658.z) * (fract((_2631.x + _2631.y) * _2631.z) - 0.5));
                _2854++;
                continue;
            }
            float3 _2408 = _2853 + (_2855 * 0.60000002384185791015625);
            float3 _2419 = fast::normalize(_960 + ((_2408 - (_960 * dot(_2408, _960))) * 0.12999999523162841796875));
            float3 _1409 = ((_1105 * fast::clamp(_123.u_Gain.x + dot(_123.u_Gain.yzw, _2419), 0.119999997317790985107421875, 3.5)) + (((_1105 * 1.10000002384185791015625) + (float3(0.89999997615814208984375, 1.2000000476837158203125, 1.2999999523162841796875) * (0.4000000059604644775390625 * dot(_1105, float3(0.2989999949932098388671875, 0.58700001239776611328125, 0.114000000059604644775390625))))) * (_123.u_Gain.x * powr(fast::max(dot(_2419, fast::normalize(fast::normalize(((_123.u_Gain.yzw / float3(fast::max(_123.u_Gain.x, 0.0500000007450580596923828125))) + float3(0.0, -0.25, 0.0)) + (_1391 * 0.20000000298023223876953125)) + _1391)), 0.0), 24.0)))) * fast::clamp(_1383 / float3(fast::max(dot(_1383, float3(0.2989999949932098388671875, 0.58700001239776611328125, 0.114000000059604644775390625)), 0.0199999995529651641845703125)), float3(0.60000002384185791015625), float3(1.60000002384185791015625));
            float3 _2860;
            if (_972)
            {
                float3 _1431 = u_Lighter.sample(u_LighterSmplr, _861).xyz;
                _2860 = _1409 * mix(float3(1.0), fast::min(_1431 / fast::max(float3(1.0) - _1431, float3(0.0500000007450580596923828125)), float3(1.0)), float3(0.800000011920928955078125));
            }
            else
            {
                _2860 = _1409;
            }
            float _1456 = dot(_1370, float3(0.333000004291534423828125)) / ((dot(_1105, float3(0.333000004291534423828125)) * _2321) + 0.02999999932944774627685546875);
            out.o_Color = float4(fast::min(mix(_2860, _1370, float3((_2858 * (1.0 - (_1304 * smoothstep(0.0040000001899898052215576171875, 0.02199999988079071044921875, in.v_Moved)))) * (1.0 - (_1307 * ((smoothstep(3.0, 4.19999980926513671875, _1456 - (1.60000002384185791015625 * fast::min(in.v_Now.w, 0.0))) + 1.0) - smoothstep(0.119999997317790985107421875, 0.300000011920928955078125, _1456)))))) * _2865, float3(1.0)), 1.0);
            break;
        } while(false);
        return out;
    }
    """

  static let statueTextures = ["u_CamY": 0, "u_CamC": 1, "u_RestTex": 2, "u_Filled": 3, "u_Lighter": 4, "u_Tone": 5]

  static let restFragment = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct RestF
    {
        float4 u_Row;
        float4 u_Gain;
    };

    struct rest_fragment_main_out
    {
        float4 o_Color [[color(0)]];
        float4 o_Made [[color(1)]];
    };

    struct rest_fragment_main_in
    {
        float3 v_Pos [[user(locn0)]];
        float3 v_Rest [[user(locn1)]];
        float4 v_Color [[user(locn3)]];
        float v_Moved [[user(locn4)]];
        float3 v_From [[user(locn5)]];
    };

    fragment rest_fragment_main_out rest_fragment_main(rest_fragment_main_in in [[stage_in]], constant RestF& _13 [[buffer(0)]])
    {
        rest_fragment_main_out out = {};
        float _33 = fast::clamp(dot(_13.u_Row, float4(in.v_Pos, 1.0)) * 0.0625, 0.0, 0.99989998340606689453125);
        float _39 = floor(_33 * 255.0) * 0.0039215688593685626983642578125;
        out.o_Color = float4(_39, (_33 - _39) * 255.0, smoothstep(0.0007999999797903001308441162109375, 0.0024999999441206455230712890625, in.v_Moved), 1.0);
        out.o_Made = float4(fast::min(in.v_Color.xyz * fast::clamp(_13.u_Gain.x + (in.v_From.z * dot(_13.u_Gain.yzw, fast::normalize(in.v_Rest))), 0.119999997317790985107421875, 3.5), float3(1.0)), 1.0);
        return out;
    }
    """

  static let fillVertex = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct fill_vertex_main_out
    {
        float2 v_Uv [[user(locn0)]];
        float4 gl_Position [[position]];
    };

    struct fill_vertex_main_in
    {
        float2 a_Pos [[attribute(0)]];
    };

    vertex fill_vertex_main_out fill_vertex_main(fill_vertex_main_in in [[stage_in]])
    {
        fill_vertex_main_out out = {};
        out.v_Uv = float2(0.5 + (0.5 * in.a_Pos.x), 0.5 - (0.5 * in.a_Pos.y));
        out.gl_Position = float4(in.a_Pos, 0.0, 1.0);
        return out;
    }
    """

  static let fillFragment = """
    #include <metal_stdlib>
    #include <simd/simd.h>

    using namespace metal;

    struct FillF
    {
        float4 u_Step;
    };

    struct fill_fragment_main_out
    {
        float4 o_Color [[color(0)]];
    };

    struct fill_fragment_main_in
    {
        float2 v_Uv [[user(locn0)]];
    };

    fragment fill_fragment_main_out fill_fragment_main(fill_fragment_main_in in [[stage_in]], constant FillF& _14 [[buffer(0)]], texture2d<float> u_Rough [[texture(0)]], texture2d<float> u_Fine [[texture(1)]], texture2d<float> u_Made [[texture(2)]], sampler u_RoughSmplr [[sampler(0)]], sampler u_FineSmplr [[sampler(1)]], sampler u_MadeSmplr [[sampler(2)]])
    {
        fill_fragment_main_out out = {};
        bool _28 = _14.u_Step.z < 0.5;
        bool _36;
        if (!_28)
        {
            _36 = _14.u_Step.z > 2.5;
        }
        else
        {
            _36 = _28;
        }
        if (_36)
        {
            float _331;
            _331 = 0.0;
            for (int _330 = 0; _330 < 12; )
            {
                float _58 = float(_330) * 0.52359879016876220703125;
                float2 _77 = float2(cos(_58), sin(_58));
                _331 = fast::max(fast::max(_331, u_Rough.sample(u_RoughSmplr, (in.v_Uv + ((_14.u_Step.xy * _14.u_Step.w) * _77))).z), u_Rough.sample(u_RoughSmplr, (in.v_Uv + (((_14.u_Step.xy * 0.5) * _14.u_Step.w) * _77))).z);
                _330++;
                continue;
            }
            float4 _110 = u_Fine.sample(u_FineSmplr, in.v_Uv);
            float4 _115 = u_Rough.sample(u_RoughSmplr, in.v_Uv);
            float _116 = _115.w;
            if (_28)
            {
                out.o_Color = float4(_110.xyz, (1.0 - _331) * (1.0 - _116));
            }
            else
            {
                float3 _151 = fast::clamp(_110.xyz / fast::max(u_Made.sample(u_MadeSmplr, in.v_Uv).xyz, float3(0.0199999995529651641845703125)), float3(0.119999997317790985107421875), float3(3.0));
                out.o_Color = float4(_151 / (float3(1.0) + _151), (1.0 - _331) * _116);
            }
        }
        else
        {
            if (_14.u_Step.z < 1.5)
            {
                int _323;
                float4 _324;
                float _325;
                _325 = 0.0;
                _324 = float4(0.0);
                _323 = -1;
                float4 _328;
                float _329;
                for (; _323 <= 2; _325 = _329, _324 = _328, _323++)
                {
                    _329 = _325;
                    _328 = _324;
                    for (int _326 = -1; _326 <= 2; )
                    {
                        float2 _201 = float2(float(_326), float(_323)) - float2(0.5);
                        float _208 = exp((-0.5) * dot(_201, _201));
                        float4 _216 = u_Fine.sample(u_FineSmplr, (in.v_Uv + (_14.u_Step.xy * _201)));
                        float _221 = _216.w;
                        _329 += _208;
                        _328 += (float4(_216.xyz * _221, _221) * _208);
                        _326++;
                        continue;
                    }
                }
                out.o_Color = float4(_324.xyz / float3(fast::max(_324.w, 9.9999997473787516355514526367188e-05)), fast::clamp((2.0 * _324.w) / _325, 0.0, 1.0));
            }
            else
            {
                float4 _262 = u_Fine.sample(u_FineSmplr, in.v_Uv);
                out.o_Color = float4(mix((((u_Rough.sample(u_RoughSmplr, (in.v_Uv + (_14.u_Step.xy * float2(0.5)))).xyz + u_Rough.sample(u_RoughSmplr, (in.v_Uv + (_14.u_Step.xy * float2(-0.5, 0.5)))).xyz) + u_Rough.sample(u_RoughSmplr, (in.v_Uv + (_14.u_Step.xy * float2(0.5, -0.5)))).xyz) + u_Rough.sample(u_RoughSmplr, (in.v_Uv + (_14.u_Step.xy * float2(-0.5)))).xyz) * 0.25, _262.xyz, float3(_262.w)), 1.0);
            }
        }
        return out;
    }
    """

  static let fillTextures = ["u_Rough": 0, "u_Fine": 1, "u_Made": 2]
}
