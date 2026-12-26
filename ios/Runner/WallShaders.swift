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
        float3 a_Uv [[attribute(0)]];
        float4 a_Shape [[attribute(1)]];
        float4 a_Fill [[attribute(2)]];
    };

    vertex figure_vertex_main_out figure_vertex_main(figure_vertex_main_in in [[stage_in]], constant FigureV& _24 [[buffer(0)]])
    {
        figure_vertex_main_out out = {};
        float3 _39 = float3((in.a_Uv.x - 0.5) * _24.size.x, 0.0, (in.a_Uv.y - 0.5) * _24.size.y);
        out.v_Uv = in.a_Uv.xy;
        float2 _75 = smoothstep(_24.u_Seen.xy, _24.u_Seen.xy + float2(0.119999997317790985107421875), in.a_Uv.xy) * (float2(1.0) - smoothstep(_24.u_Seen.zw - float2(0.119999997317790985107421875), _24.u_Seen.zw, in.a_Uv.xy));
        float _82 = _75.x * _75.y;
        float3 _330;
        if (_24.u_Move.z > 0.5)
        {
            float _105 = 1.0 - in.a_Shape.y;
            float3 _323 = _39;
            _323.y = (((in.a_Shape.x * _24.size.z) * _24.u_Move.x) * (1.0 + (_24.u_Move.y * _105))) * _82;
            float3 _141 = mix(_323, (float3x3(_24.headRot[0].xyz, _24.headRot[1].xyz, _24.headRot[2].xyz) * (_323 - _24.neck.xyz)) + _24.neck.xyz, float3(in.a_Shape.y * _82));
            out.v_Fill = float3(in.a_Fill.zw, in.a_Uv.z * smoothstep(0.1500000059604644775390625, 0.75, _24.u_Move.x * _82));
            out.v_Shade = 1.0 + (((in.a_Shape.w * _24.u_Move.w) * _24.u_Move.x) * _82);
            float3 _331;
            if (_24.size.w > 0.0)
            {
                float _197 = ((_105 * smoothstep(0.07999999821186065673828125, 0.4000000059604644775390625, in.a_Shape.x)) * _24.u_Move.x) * _82;
                float _214 = ((11.0 * in.a_Uv.x) + (6.0 * in.a_Uv.y)) - _24.neck.w;
                float _233 = ((17.0 * in.a_Uv.x) - (9.0 * in.a_Uv.y)) - (2.0 * _24.neck.w);
                float3 _326 = _141;
                _326.y = _141.y + ((_24.size.w * _197) * (sin(_214) + (0.3499999940395355224609375 * sin(_233))));
                float _264 = cos(_214);
                _326.x = _141.x + (((0.4000000059604644775390625 * _24.size.w) * _197) * _264);
                out.v_Shade += ((0.070000000298023223876953125 * _197) * (_264 + (0.3499999940395355224609375 * cos(_233))));
                _331 = _326;
            }
            else
            {
                _331 = _141;
            }
            _330 = _331;
        }
        else
        {
            out.v_Fill = float3(in.a_Fill.xy, smoothstep(0.0599999986588954925537109375, 0.2199999988079071044921875, in.a_Shape.x) * _82);
            out.v_Shade = 1.0 - (((in.a_Shape.z * 0.4199999868869781494140625) * _24.u_Move.x) * _82);
            _330 = _39;
        }
        out.gl_Position = _24.u_Mvp * float4(_330, 1.0);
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

    constant bool _6153 = {};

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
            float2 _1706 = dfdx(in.v_Uv);
            float2 _1709 = dfdy(in.v_Uv);
            float4 _1714 = u_Mask.sample(u_MaskSmplr, in.v_Uv);
            float _1716 = 2.0 * _1714.x;
            if (_191.u_MoveF.z < 0.5)
            {
                float4 _1882 = _191.u_MvpF * float4((in.v_Uv.x - 0.5) * _191.sizeF.x, 0.0, (in.v_Uv.y - 0.5) * _191.sizeF.y, 1.0);
                float3x3 _1891 = float3x3(_191.ndcToUv[0].xyz, _191.ndcToUv[1].xyz, _191.ndcToUv[2].xyz);
                float2 _1909 = float2(1.0) - abs(float2(1.0) - abs((_1891 * float3(_1882.xy / float2(_1882.w), 1.0)).xy));
                float4 _1918 = u_CamY.sample(u_CamYSmplr, _1909);
                float _1919 = _1918.x;
                float4 _1922 = u_CamC.sample(u_CamCSmplr, _1909);
                float2 _1925 = _1922.xy - float2(0.5);
                float _1928 = _1925.y;
                float _1933 = _1925.x;
                float3 _1948 = fast::clamp(float3(_1919 + (1.401999950408935546875 * _1928), (_1919 - (0.3441359996795654296875 * _1933)) - (0.71413600444793701171875 * _1928), _1919 + (1.77199995517730712890625 * _1933)), float3(0.0), float3(1.0));
                float _1732 = fast::min(_1716, 1.0) * in.v_Fill.z;
                float3 _6433;
                if (_1732 > 0.0)
                {
                    float2 _1741 = in.v_Uv + in.v_Fill.xy;
                    float4 _1969 = _191.u_MvpF * float4((_1741.x - 0.5) * _191.sizeF.x, 0.0, (_1741.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _1996 = float2(1.0) - abs(float2(1.0) - abs((_1891 * float3(_1969.xy / float2(_1969.w), 1.0)).xy));
                    float4 _2005 = u_CamY.sample(u_CamYSmplr, _1996);
                    float _2006 = _2005.x;
                    float2 _2012 = u_CamC.sample(u_CamCSmplr, _1996).xy - float2(0.5);
                    float _2015 = _2012.y;
                    float _2020 = _2012.x;
                    _6433 = mix(_1948, fast::clamp(float3(_2006 + (1.401999950408935546875 * _2015), (_2006 - (0.3441359996795654296875 * _2020)) - (0.71413600444793701171875 * _2015), _2006 + (1.77199995517730712890625 * _2020)), float3(0.0), float3(1.0)), float3(_1732));
                }
                else
                {
                    _6433 = _1948;
                }
                out.o_Color = float4(_6433 * in.v_Shade, 1.0);
                break;
            }
            float _1766 = mix(1.0, fast::max(_1716 - 1.0, 0.0), smoothstep(0.0, 0.119999997317790985107421875, _191.u_MoveF.x));
            if (_1766 < 0.0040000001899898052215576171875)
            {
                discard_fragment();
            }
            float _2044;
            bool _6149;
            do
            {
                _2044 = _191.u_Face.x;
                bool _2045 = _2044 > 0.0;
                bool _2063;
                if (!_2045)
                {
                    bool _2050 = _191.u_Iris[0].z > 0.0;
                    bool _2061;
                    if (_2050)
                    {
                        _2061 = (abs(_191.u_Face.y) + abs(_191.u_Face.z)) > 0.001000000047497451305389404296875;
                    }
                    else
                    {
                        _2061 = _2050;
                    }
                    _2063 = _2061;
                }
                else
                {
                    _2063 = _2045;
                }
                if (_2063)
                {
                    bool _6145;
                    bool _6150;
                    int _6144 = 0;
                    for (;;)
                    {
                        if (_6144 < 2)
                        {
                            if (all(abs(in.v_Uv - _191.u_Eyes[_6144].xy) < (float2(0.5, 1.2000000476837158203125) * _191.u_Eyes[_6144].zw)))
                            {
                                _6150 = true;
                                _6145 = true;
                                break;
                            }
                            _6144++;
                            continue;
                        }
                        else
                        {
                            _6150 = _6153;
                            _6145 = false;
                            break;
                        }
                    }
                    if (_6145)
                    {
                        _6149 = _6150;
                        break;
                    }
                }
                float2 _2107 = (in.v_Uv - _191.u_Mouth.xy) - float2(0.0, _191.u_Tilt.z * (in.v_Uv.x - _191.u_Mouth.x));
                bool _2110 = _191.u_Face.w > 0.00999999977648258209228515625;
                bool _2124;
                if (_2110)
                {
                    _2124 = abs(_2107.x) < ((0.5 * _191.u_Mouth.z) * (1.0 + _191.u_Glint.w));
                }
                else
                {
                    _2124 = _2110;
                }
                bool _2142;
                if (_2124)
                {
                    _2142 = abs(_2107.y) < ((1.2999999523162841796875 * _191.u_Mouth.w) + (abs(_191.u_Tilt.w) * (1.0 + _191.u_Glint.w)));
                }
                else
                {
                    _2142 = _2124;
                }
                _6149 = _2142;
                break;
            } while(false);
            int _1777 = _6149 ? 4 : 1;
            float3 _6156;
            float2 _6157;
            _6157 = select(float2(0.125, 0.375), float2(0.0), bool2(_1777 == 1));
            _6156 = float3(0.0);
            float3 _1812;
            float2 _1818;
            for (int _6155 = 0; _6155 < _1777; _6157 = _1818, _6156 = _1812, _6155++)
            {
                float2 _1808 = (in.v_Uv + (_1706 * _6157.x)) + (_1709 * _6157.y);
                float2 _6160;
                float _6171;
                float4 _6194;
                float2 _6211;
                float _6227;
                float _6243;
                float _6261;
                float _6281;
                _6281 = 0.0;
                _6261 = 0.0;
                _6243 = 0.0;
                _6227 = 0.0;
                _6211 = _1808;
                _6194 = float4(0.0);
                _6171 = 1.0;
                _6160 = _1808;
                float2 _6434;
                float _6439;
                float4 _6443;
                float2 _6452;
                float _6461;
                float _6470;
                float _6478;
                float _6485;
                for (int _6158 = 0; _6158 < 2; _6281 = _6485, _6261 = _6478, _6243 = _6470, _6227 = _6461, _6211 = _6452, _6194 = _6443, _6171 = _6439, _6160 = _6434, _6158++)
                {
                    if (_191.u_Eyes[_6158].z <= 0.0)
                    {
                        _6485 = _6281;
                        _6478 = _6261;
                        _6470 = _6243;
                        _6461 = _6227;
                        _6452 = _6211;
                        _6443 = _6194;
                        _6439 = _6171;
                        _6434 = _6160;
                        continue;
                    }
                    bool _2236 = _6158 == 0;
                    float _6414;
                    if (_2236)
                    {
                        _6414 = _191.u_Tilt.x;
                    }
                    else
                    {
                        _6414 = _191.u_Tilt.y;
                    }
                    float _2762;
                    float _2770;
                    bool _2247 = _191.u_Iris[_6158].z > 0.0;
                    float4 _6416;
                    do
                    {
                        float4 _2760 = float4(_6160, 0.0, 1.0);
                        _2762 = _191.u_Eyes[_6158].z;
                        float _2763 = _2762 * 0.5;
                        float _2766 = _191.u_Eyes[_6158].w * 0.5;
                        _2770 = _191.u_Eyes[_6158].x;
                        float _2771 = _6160.x - _2770;
                        float _2773 = _2771 / _2763;
                        if (abs(_2773) >= 1.0)
                        {
                            _6416 = _2760;
                            break;
                        }
                        float _2792 = (_6160.y - (_6414 * _2771)) - _191.u_Eyes[_6158].y;
                        float _2796 = 1.0 - (_2773 * _2773);
                        float _2797 = sqrt(_2796);
                        float _2801 = (_191.u_Eyes[_6158].w * (-0.425000011920928955078125)) * _2797;
                        float _2807 = _2801 - ((_191.u_Eyes[_6158].w * 0.625) * _2797);
                        float _2810 = _2766 * _2797;
                        float _2815 = mix(_2801, _2810, _2044);
                        if ((_2792 <= _2807) || (_2792 >= _2810))
                        {
                            _6416 = _2760;
                            break;
                        }
                        if (_2792 < _2815)
                        {
                            float _2833 = (_191.u_Eyes[_6158].w * 0.20999999344348907470703125) * _2797;
                            float _2836 = _2815 - _2792;
                            float _2847 = fast::clamp((_2792 - _2807) / fast::max((_2815 - _2833) - _2807, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                            float _6415;
                            if (_2836 < _2833)
                            {
                                _6415 = _2801 - _2836;
                            }
                            else
                            {
                                _6415 = mix(_2807, _2801 - _2833, _2847);
                            }
                            float _2875 = (_2044 * smoothstep(0.0, 0.25, _2847)) * smoothstep(_2833 * 0.60000002384185791015625, _2833 * 1.39999997615814208984375, _2836);
                            _6416 = float4(_6160.x, (_6160.y + _6415) - _2792, ((0.039999999105930328369140625 * _2762) * _2875) * _2044, 1.0 + (((0.1599999964237213134765625 * _2875) * _2797) * sin(3.1415927410125732421875 * _2847)));
                            break;
                        }
                        float _2905 = _2792 / _2766;
                        float _2914 = fast::clamp(_2796 - (_2905 * _2905), 0.0, 1.0);
                        float _2930 = 1.0 - ((0.300000011920928955078125 * _2044) * (1.0 - smoothstep(0.0, _191.u_Eyes[_6158].w * 0.17499999701976776123046875, _2792 - _2815)));
                        if (_2247)
                        {
                            _6416 = float4(_6160, 0.0, _2930);
                            break;
                        }
                        _6416 = float4(_6160 - (float2((_191.u_Face.y * 0.17000000178813934326171875) * _2763, (_191.u_Face.z * 0.119999997317790985107421875) * _2766) * (_2914 * (2.0 - _2914))), 0.0, _2930);
                        break;
                    } while(false);
                    bool _2275;
                    if (_2247)
                    {
                        _2275 = all(abs(_6416.xy - _191.u_Eyes[_6158].xy) < (_191.u_Eyes[_6158].zw * 0.699999988079071044921875));
                    }
                    else
                    {
                        _2275 = _2247;
                    }
                    float4 _6445;
                    float2 _6454;
                    if (_2275)
                    {
                        float _2974 = 0.5 * _191.u_Iris[_6158].z;
                        float _2980 = 0.5 * _2762;
                        float _3006 = _191.u_Face.y * ((_191.u_Face.y < 0.0) ? fast::max((_191.u_Iris[_6158].x - _2974) - (_2770 - _2980), 0.0) : fast::max((_2770 + _2980) - (_191.u_Iris[_6158].x + _2974), 0.0));
                        float _3012 = (_191.u_Face.z * 0.07999999821186065673828125) * _191.u_Iris[_6158].w;
                        float2 _3040 = _191.u_Iris[_6158].zw * 0.5;
                        float2 _3041 = abs((_6416.xy - float2(_3006, _3012)) - _191.u_Iris[_6158].xy) / _3040;
                        float2 _3044 = _3041 * _3041;
                        float _3049 = 1.0 - smoothstep(0.75, 1.25, dot(_3044, _3044));
                        float2 _3061 = abs(_6416.xy - _191.u_Iris[_6158].xy) / _3040;
                        float2 _3064 = _3061 * _3061;
                        float _2292 = _191.u_Iris[_6158].x - (0.5 * _191.u_Iris[_6158].z);
                        _6454 = float2(_2292 - (0.64999997615814208984375 * abs(_6416.x - _2292)), _6416.y);
                        _6445 = float4(_3006, _3012, _3049, fast::max((1.0 - smoothstep(0.75, 1.25, dot(_3064, _3064))) - _3049, 0.0));
                    }
                    else
                    {
                        _6454 = _6211;
                        _6445 = _6194;
                    }
                    bool _2311 = _6416.z > 0.0;
                    float _6471;
                    float _6479;
                    float _6486;
                    if (_2311)
                    {
                        float _6427;
                        if (_2236)
                        {
                            _6427 = _191.u_Tilt.x;
                        }
                        else
                        {
                            _6427 = _191.u_Tilt.y;
                        }
                        _6486 = _6416.z / ((0.039999999105930328369140625 * _191.u_Eyes[_6158].z) * fast::max(_2044, 0.001000000047497451305389404296875));
                        _6479 = ((_191.u_Glint.z > 0.0) ? _191.u_Glint.z : 1.35000002384185791015625) * _191.u_Eyes[_6158].w;
                        _6471 = _6427;
                    }
                    else
                    {
                        _6486 = _6281;
                        _6479 = _6261;
                        _6471 = _6243;
                    }
                    _6485 = _6486;
                    _6478 = _6479;
                    _6470 = _6471;
                    _6461 = _2311 ? _6416.z : _6227;
                    _6452 = _6454;
                    _6443 = _6445;
                    _6439 = _6171 * _6416.w;
                    _6434 = _6416.xy;
                }
                bool _2356 = _191.u_Mouth.z > 0.0;
                bool _2362;
                if (_2356)
                {
                    _2362 = _191.u_Glint.w > 0.5;
                }
                else
                {
                    _2362 = _2356;
                }
                float2 _6187;
                float _6294;
                float _6312;
                float _6327;
                if (_2362)
                {
                    float3 _6181;
                    do
                    {
                        float _3095 = _6160.x - _191.u_Mouth.x;
                        float _3099 = _3095 / (0.5 * _191.u_Mouth.z);
                        float _3112 = (_191.u_Tilt.z * _3095) + ((_191.u_Tilt.w * _3099) * _3099);
                        float _3119 = (_6160.y - _3112) - _191.u_Mouth.y;
                        float _3121 = 1.7000000476837158203125 * _191.u_Mouth.w;
                        float _3128 = fast::max((2.2999999523162841796875 * _191.u_Mouth.w) - _3112, 0.800000011920928955078125 * _191.u_Mouth.w);
                        bool _3131 = abs(_3099) >= 2.0;
                        bool _3139;
                        if (!_3131)
                        {
                            _3139 = _3119 < (_191.u_Mouth.w * (-1.7000000476837158203125));
                        }
                        else
                        {
                            _3139 = _3131;
                        }
                        if (_3139 || (_3119 > _3128))
                        {
                            _6181 = float3(_6160, 1.0);
                            break;
                        }
                        float _3154 = fast::max(0.0, 1.0 - (_3099 * _3099));
                        float _3170 = (((1.14999997615814208984375 * _191.u_Face.w) * _191.u_Mouth.w) * _3154) * sqrt(_3154);
                        float _3177 = ((0.800000011920928955078125 * _191.u_Face.w) * _191.u_Mouth.w) * (0.5 * (1.0 + cos(_3099 * 1.57079637050628662109375)));
                        float _3180 = _3170 - _3177;
                        float _3184 = -_3177;
                        float _6176;
                        if (_3119 < _3184)
                        {
                            _6176 = (_191.u_Mouth.w * (-1.7000000476837158203125)) + (((_3119 + _3121) * _3121) / fast::max(_3121 - _3177, 9.9999999747524270787835121154785e-07));
                        }
                        else
                        {
                            float _6177;
                            if (_3119 < _3180)
                            {
                                _6177 = _3180 - _3119;
                            }
                            else
                            {
                                float _3221 = 1.0 - fast::clamp((_3119 - _3180) / fast::max(_3128 - _3180, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                                _6177 = _3119 - ((_3180 * _3221) * _3221);
                            }
                            _6176 = _6177;
                        }
                        float _6178;
                        if (_3119 >= _3184)
                        {
                            _6178 = 1.0 - ((0.699999988079071044921875 * fast::min(1.0, _3170 / (0.5 * _191.u_Mouth.w))) * (1.0 - smoothstep(0.100000001490116119384765625, 1.0, (_3119 + _3177) / fast::max(_3170 + (0.119999997317790985107421875 * _191.u_Mouth.w), 9.9999999747524270787835121154785e-07))));
                        }
                        else
                        {
                            _6178 = 1.0;
                        }
                        _6181 = float3(_6160.x, (_6160.y + _6176) - _3119, _6178);
                        break;
                    } while(false);
                    _6327 = _6171 * _6181.z;
                    _6312 = 0.0;
                    _6294 = 0.0;
                    _6187 = _6181.xy;
                }
                else
                {
                    float2 _6188;
                    float _6302;
                    float _6320;
                    float _6328;
                    if (_2356)
                    {
                        float4 _6164;
                        float _6165;
                        do
                        {
                            float _3300 = 1.60000002384185791015625 * _191.u_Mouth.w;
                            float _3302 = 5.0 * _191.u_Mouth.w;
                            float _3307 = _6160.x - _191.u_Mouth.x;
                            float _3309 = _3307 / (_191.u_Mouth.z * 0.5);
                            float _3328 = ((_6160.y - (_191.u_Tilt.z * _3307)) - ((_191.u_Tilt.w * _3309) * _3309)) - _191.u_Mouth.y;
                            bool _3331 = abs(_3309) >= 1.5;
                            bool _3339;
                            if (!_3331)
                            {
                                _3339 = _3328 < (_191.u_Mouth.w * (-1.60000002384185791015625));
                            }
                            else
                            {
                                _3339 = _3331;
                            }
                            if (_3339 || (_3328 > _3302))
                            {
                                _6165 = 1.0;
                                _6164 = float4(_6160, 0.0, 0.0);
                                break;
                            }
                            float _3354 = fast::max(0.0, 1.0 - (_3309 * _3309));
                            float _3366 = (_191.u_Face.w * _191.u_Mouth.w) * _3354;
                            float _3368 = 0.14000000059604644775390625 * _3366;
                            float _3374 = 0.5 * fast::min(1.0, (5.0 * _3366) / _191.u_Mouth.w);
                            float _3377 = _3366 * (-0.14000000059604644775390625);
                            if ((_3328 >= _3377) && (_3328 < _3366))
                            {
                                float _3386 = _3328 + _3368;
                                float _3389 = _3366 - _3328;
                                float _3394 = _3366 + _3368;
                                float _3396 = fast::min(0.449999988079071044921875 * _191.u_Mouth.w, 0.699999988079071044921875 * _3394);
                                float _6163;
                                if (_3386 < (0.4000000059604644775390625 * _3389))
                                {
                                    _6163 = -_3386;
                                }
                                else
                                {
                                    _6163 = _3389;
                                }
                                _6165 = 1.0 - _3374;
                                _6164 = float4(_6160.x, (_6160.y + _6163) - _3328, fast::min(smoothstep(0.0, 0.300000011920928955078125 * _3396, _3386), smoothstep(0.0, _3396, _3389)), (smoothstep(0.3499999940395355224609375, 0.800000011920928955078125, _3386 / fast::max(_3394, 9.9999999747524270787835121154785e-07)) * smoothstep(0.0, 0.449999988079071044921875, _3354 - 0.3499999940395355224609375)) * fast::min(1.0, (1.39999997615814208984375 * _3366) / _191.u_Mouth.w));
                                break;
                            }
                            bool _3448 = _3328 < 0.0;
                            float _6161;
                            if (_3448)
                            {
                                _6161 = _3377 - _3328;
                            }
                            else
                            {
                                _6161 = _3328 - _3366;
                            }
                            float _6162;
                            if (_3448)
                            {
                                _6162 = (_191.u_Mouth.w * (-1.60000002384185791015625)) + (((_3328 + _3300) * _3300) / fast::max(_3300 - _3368, 9.9999999747524270787835121154785e-07));
                            }
                            else
                            {
                                float _3494 = fast::clamp((_3328 - _3366) / fast::max(_3302 - _3366, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                                float _3507 = 1.0 - _3494;
                                _6162 = fast::max(_3328 - ((((mix(_3354, (1.0 + cos(_3309 * 2.094395160675048828125)) * 0.425000011920928955078125, smoothstep(0.0, 0.3499999940395355224609375, _3494)) * _191.u_Face.w) * _191.u_Mouth.w) * _3507) * _3507), 0.0);
                            }
                            _6165 = 1.0 - (_3374 * (1.0 - smoothstep(0.0, 0.319999992847442626953125 * _191.u_Mouth.w, _6161)));
                            _6164 = float4(_6160.x, (_6160.y + _6162) - _3328, 0.0, 0.0);
                            break;
                        } while(false);
                        _6328 = _6171 * _6165;
                        _6320 = _6164.w;
                        _6302 = _6164.z;
                        _6188 = _6164.xy;
                    }
                    else
                    {
                        _6328 = _6171;
                        _6320 = 0.0;
                        _6302 = 0.0;
                        _6188 = _6160;
                    }
                    _6327 = _6328;
                    _6312 = _6320;
                    _6294 = _6302;
                    _6187 = _6188;
                }
                float4 _3548 = _191.u_MvpF * float4((_6187.x - 0.5) * _191.sizeF.x, 0.0, (_6187.y - 0.5) * _191.sizeF.y, 1.0);
                float3x3 _3557 = float3x3(_191.ndcToUv[0].xyz, _191.ndcToUv[1].xyz, _191.ndcToUv[2].xyz);
                float2 _3575 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_3548.xy / float2(_3548.w), 1.0)).xy));
                float4 _3584 = u_CamY.sample(u_CamYSmplr, _3575);
                float _3585 = _3584.x;
                float4 _3588 = u_CamC.sample(u_CamCSmplr, _3575);
                float2 _3591 = _3588.xy - float2(0.5);
                float _3594 = _3591.y;
                float _3599 = _3591.x;
                float3 _3614 = fast::clamp(float3(_3585 + (1.401999950408935546875 * _3594), (_3585 - (0.3441359996795654296875 * _3599)) - (0.71413600444793701171875 * _3594), _3585 + (1.77199995517730712890625 * _3599)), float3(0.0), float3(1.0));
                float3 _6204;
                if (in.v_Fill.z > 0.0)
                {
                    float2 _2413 = _6187 + in.v_Fill.xy;
                    float4 _3635 = _191.u_MvpF * float4((_2413.x - 0.5) * _191.sizeF.x, 0.0, (_2413.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3662 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_3635.xy / float2(_3635.w), 1.0)).xy));
                    float4 _3671 = u_CamY.sample(u_CamYSmplr, _3662);
                    float _3672 = _3671.x;
                    float2 _3678 = u_CamC.sample(u_CamCSmplr, _3662).xy - float2(0.5);
                    float _3681 = _3678.y;
                    float _3686 = _3678.x;
                    _6204 = mix(_3614, fast::clamp(float3(_3672 + (1.401999950408935546875 * _3681), (_3672 - (0.3441359996795654296875 * _3686)) - (0.71413600444793701171875 * _3681), _3672 + (1.77199995517730712890625 * _3686)), float3(0.0), float3(1.0)), float3(in.v_Fill.z));
                }
                else
                {
                    _6204 = _3614;
                }
                float3 _6253;
                if ((_6194.z + _6194.w) > 0.0)
                {
                    float2 _2438 = _6187 - _6194.xy;
                    float4 _3722 = _191.u_MvpF * float4((_2438.x - 0.5) * _191.sizeF.x, 0.0, (_2438.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3749 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_3722.xy / float2(_3722.w), 1.0)).xy));
                    float4 _3758 = u_CamY.sample(u_CamYSmplr, _3749);
                    float _3759 = _3758.x;
                    float2 _3765 = u_CamC.sample(u_CamCSmplr, _3749).xy - float2(0.5);
                    float _3768 = _3765.y;
                    float _3773 = _3765.x;
                    float4 _3809 = _191.u_MvpF * float4((_6211.x - 0.5) * _191.sizeF.x, 0.0, (_6211.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3836 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_3809.xy / float2(_3809.w), 1.0)).xy));
                    float4 _3845 = u_CamY.sample(u_CamYSmplr, _3836);
                    float _3846 = _3845.x;
                    float2 _3852 = u_CamC.sample(u_CamCSmplr, _3836).xy - float2(0.5);
                    float _3855 = _3852.y;
                    float _3860 = _3852.x;
                    _6253 = ((_6204 * ((1.0 - _6194.z) - _6194.w)) + (fast::clamp(float3(_3759 + (1.401999950408935546875 * _3768), (_3759 - (0.3441359996795654296875 * _3773)) - (0.71413600444793701171875 * _3768), _3759 + (1.77199995517730712890625 * _3773)), float3(0.0), float3(1.0)) * _6194.z)) + (fast::clamp(float3(_3846 + (1.401999950408935546875 * _3855), (_3846 - (0.3441359996795654296875 * _3860)) - (0.71413600444793701171875 * _3855), _3846 + (1.77199995517730712890625 * _3860)), float3(0.0), float3(1.0)) * _6194.w);
                }
                else
                {
                    _6253 = _6204;
                }
                float3 _6306;
                if (_6227 > 0.0)
                {
                    float2 _2458 = float2(_6227, _6227 * _6243);
                    float2 _2462 = _2458 * 2.0;
                    float2 _2463 = _6187 - _2462;
                    float4 _3896 = _191.u_MvpF * float4((_2463.x - 0.5) * _191.sizeF.x, 0.0, (_2463.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _3923 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_3896.xy / float2(_3896.w), 1.0)).xy));
                    float4 _3932 = u_CamY.sample(u_CamYSmplr, _3923);
                    float _3933 = _3932.x;
                    float2 _3939 = u_CamC.sample(u_CamCSmplr, _3923).xy - float2(0.5);
                    float _3942 = _3939.y;
                    float _3947 = _3939.x;
                    float2 _2468 = _6187 - _2458;
                    float4 _3983 = _191.u_MvpF * float4((_2468.x - 0.5) * _191.sizeF.x, 0.0, (_2468.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4010 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_3983.xy / float2(_3983.w), 1.0)).xy));
                    float4 _4019 = u_CamY.sample(u_CamYSmplr, _4010);
                    float _4020 = _4019.x;
                    float2 _4026 = u_CamC.sample(u_CamCSmplr, _4010).xy - float2(0.5);
                    float _4029 = _4026.y;
                    float _4034 = _4026.x;
                    float2 _2473 = _6187 + _2458;
                    float4 _4070 = _191.u_MvpF * float4((_2473.x - 0.5) * _191.sizeF.x, 0.0, (_2473.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4097 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4070.xy / float2(_4070.w), 1.0)).xy));
                    float4 _4106 = u_CamY.sample(u_CamYSmplr, _4097);
                    float _4107 = _4106.x;
                    float2 _4113 = u_CamC.sample(u_CamCSmplr, _4097).xy - float2(0.5);
                    float _4116 = _4113.y;
                    float _4121 = _4113.x;
                    float2 _2479 = _6187 + _2462;
                    float4 _4157 = _191.u_MvpF * float4((_2479.x - 0.5) * _191.sizeF.x, 0.0, (_2479.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4184 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4157.xy / float2(_4157.w), 1.0)).xy));
                    float4 _4193 = u_CamY.sample(u_CamYSmplr, _4184);
                    float _4194 = _4193.x;
                    float4 _4197 = u_CamC.sample(u_CamCSmplr, _4184);
                    float2 _4200 = _4197.xy - float2(0.5);
                    float _4203 = _4200.y;
                    float _4208 = _4200.x;
                    float3 _2482 = ((((_6253 + fast::clamp(float3(_3933 + (1.401999950408935546875 * _3942), (_3933 - (0.3441359996795654296875 * _3947)) - (0.71413600444793701171875 * _3942), _3933 + (1.77199995517730712890625 * _3947)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4020 + (1.401999950408935546875 * _4029), (_4020 - (0.3441359996795654296875 * _4034)) - (0.71413600444793701171875 * _4029), _4020 + (1.77199995517730712890625 * _4034)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4107 + (1.401999950408935546875 * _4116), (_4107 - (0.3441359996795654296875 * _4121)) - (0.71413600444793701171875 * _4116), _4107 + (1.77199995517730712890625 * _4121)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4194 + (1.401999950408935546875 * _4203), (_4194 - (0.3441359996795654296875 * _4208)) - (0.71413600444793701171875 * _4203), _4194 + (1.77199995517730712890625 * _4208)), float3(0.0), float3(1.0))) * 0.20000000298023223876953125;
                    bool _2484 = _6261 > 0.0;
                    bool _2490;
                    if (_2484)
                    {
                        _2490 = _191.u_Glint.z > 0.0;
                    }
                    else
                    {
                        _2490 = _2484;
                    }
                    float3 _6307;
                    if (_2490)
                    {
                        float2 _2496 = _1808 + float2(0.0, _6261);
                        float4 _4244 = _191.u_MvpF * float4((_2496.x - 0.5) * _191.sizeF.x, 0.0, (_2496.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _4271 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4244.xy / float2(_4244.w), 1.0)).xy));
                        float4 _4280 = u_CamY.sample(u_CamYSmplr, _4271);
                        float _4281 = _4280.x;
                        float2 _4287 = u_CamC.sample(u_CamCSmplr, _4271).xy - float2(0.5);
                        float _4290 = _4287.y;
                        float _4295 = _4287.x;
                        _6307 = mix(_2482, fast::clamp(float3(_4281 + (1.401999950408935546875 * _4290), (_4281 - (0.3441359996795654296875 * _4295)) - (0.71413600444793701171875 * _4290), _4281 + (1.77199995517730712890625 * _4295)), float3(0.0), float3(1.0)) * 0.7799999713897705078125, float3(_6281));
                    }
                    else
                    {
                        float3 _6308;
                        if (_2484)
                        {
                            float2 _2509 = _1808 + float2(0.0, _6261);
                            float2 _2512 = float2(0.300000011920928955078125 * _6227, 0.0);
                            float4 _4331 = _191.u_MvpF * float4((_2509.x - 0.5) * _191.sizeF.x, 0.0, (_2509.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4358 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4331.xy / float2(_4331.w), 1.0)).xy));
                            float4 _4367 = u_CamY.sample(u_CamYSmplr, _4358);
                            float _4368 = _4367.x;
                            float2 _4374 = u_CamC.sample(u_CamCSmplr, _4358).xy - float2(0.5);
                            float _4377 = _4374.y;
                            float _4382 = _4374.x;
                            float2 _2517 = _2509 - _2512;
                            float4 _4418 = _191.u_MvpF * float4((_2517.x - 0.5) * _191.sizeF.x, 0.0, (_2517.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4445 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4418.xy / float2(_4418.w), 1.0)).xy));
                            float4 _4454 = u_CamY.sample(u_CamYSmplr, _4445);
                            float _4455 = _4454.x;
                            float2 _4461 = u_CamC.sample(u_CamCSmplr, _4445).xy - float2(0.5);
                            float _4464 = _4461.y;
                            float _4469 = _4461.x;
                            float2 _2521 = _2509 + _2512;
                            float4 _4505 = _191.u_MvpF * float4((_2521.x - 0.5) * _191.sizeF.x, 0.0, (_2521.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4532 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4505.xy / float2(_4505.w), 1.0)).xy));
                            float4 _4541 = u_CamY.sample(u_CamYSmplr, _4532);
                            float _4542 = _4541.x;
                            float2 _4548 = u_CamC.sample(u_CamCSmplr, _4532).xy - float2(0.5);
                            float _4551 = _4548.y;
                            float _4556 = _4548.x;
                            float2 _2526 = _2512.yx;
                            float2 _2527 = _2509 - _2526;
                            float4 _4592 = _191.u_MvpF * float4((_2527.x - 0.5) * _191.sizeF.x, 0.0, (_2527.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4619 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4592.xy / float2(_4592.w), 1.0)).xy));
                            float4 _4628 = u_CamY.sample(u_CamYSmplr, _4619);
                            float _4629 = _4628.x;
                            float2 _4635 = u_CamC.sample(u_CamCSmplr, _4619).xy - float2(0.5);
                            float _4638 = _4635.y;
                            float _4643 = _4635.x;
                            float2 _2533 = _2509 + _2526;
                            float4 _4679 = _191.u_MvpF * float4((_2533.x - 0.5) * _191.sizeF.x, 0.0, (_2533.y - 0.5) * _191.sizeF.y, 1.0);
                            float2 _4706 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4679.xy / float2(_4679.w), 1.0)).xy));
                            float4 _4715 = u_CamY.sample(u_CamYSmplr, _4706);
                            float _4716 = _4715.x;
                            float2 _4722 = u_CamC.sample(u_CamCSmplr, _4706).xy - float2(0.5);
                            float _4725 = _4722.y;
                            float _4730 = _4722.x;
                            float3 _2539 = _2482 + (fast::clamp(float3(_4368 + (1.401999950408935546875 * _4377), (_4368 - (0.3441359996795654296875 * _4382)) - (0.71413600444793701171875 * _4377), _4368 + (1.77199995517730712890625 * _4382)), float3(0.0), float3(1.0)) - ((((fast::clamp(float3(_4455 + (1.401999950408935546875 * _4464), (_4455 - (0.3441359996795654296875 * _4469)) - (0.71413600444793701171875 * _4464), _4455 + (1.77199995517730712890625 * _4469)), float3(0.0), float3(1.0)) + fast::clamp(float3(_4542 + (1.401999950408935546875 * _4551), (_4542 - (0.3441359996795654296875 * _4556)) - (0.71413600444793701171875 * _4551), _4542 + (1.77199995517730712890625 * _4556)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4629 + (1.401999950408935546875 * _4638), (_4629 - (0.3441359996795654296875 * _4643)) - (0.71413600444793701171875 * _4638), _4629 + (1.77199995517730712890625 * _4643)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4716 + (1.401999950408935546875 * _4725), (_4716 - (0.3441359996795654296875 * _4730)) - (0.71413600444793701171875 * _4725), _4716 + (1.77199995517730712890625 * _4730)), float3(0.0), float3(1.0))) * 0.25));
                            _6308 = fast::max(_2539, float3(0.0));
                        }
                        else
                        {
                            _6308 = _2482;
                        }
                        _6307 = _6308;
                    }
                    _6306 = _6307;
                }
                else
                {
                    _6306 = _6253;
                }
                float3 _6337;
                if (_6294 > 0.0)
                {
                    float _2551 = 0.070000000298023223876953125 * _191.u_Mouth.z;
                    float2 _2558 = float2(_2551, _2551 * _191.u_Tilt.z);
                    float4 _4766 = _191.u_MvpF * float4((_191.u_Mouth.x - 0.5) * _191.sizeF.x, 0.0, (_191.u_Mouth.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4793 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4766.xy / float2(_4766.w), 1.0)).xy));
                    float4 _4802 = u_CamY.sample(u_CamYSmplr, _4793);
                    float _4803 = _4802.x;
                    float2 _4809 = u_CamC.sample(u_CamCSmplr, _4793).xy - float2(0.5);
                    float _4812 = _4809.y;
                    float _4817 = _4809.x;
                    float2 _2567 = _2558 * 2.0;
                    float2 _2568 = _191.u_Mouth.xy - _2567;
                    float4 _4853 = _191.u_MvpF * float4((_2568.x - 0.5) * _191.sizeF.x, 0.0, (_2568.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4880 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4853.xy / float2(_4853.w), 1.0)).xy));
                    float4 _4889 = u_CamY.sample(u_CamYSmplr, _4880);
                    float _4890 = _4889.x;
                    float2 _4896 = u_CamC.sample(u_CamCSmplr, _4880).xy - float2(0.5);
                    float _4899 = _4896.y;
                    float _4904 = _4896.x;
                    float2 _2575 = _191.u_Mouth.xy - _2558;
                    float4 _4940 = _191.u_MvpF * float4((_2575.x - 0.5) * _191.sizeF.x, 0.0, (_2575.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _4967 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_4940.xy / float2(_4940.w), 1.0)).xy));
                    float4 _4976 = u_CamY.sample(u_CamYSmplr, _4967);
                    float _4977 = _4976.x;
                    float2 _4983 = u_CamC.sample(u_CamCSmplr, _4967).xy - float2(0.5);
                    float _4986 = _4983.y;
                    float _4991 = _4983.x;
                    float2 _2582 = _191.u_Mouth.xy + _2558;
                    float4 _5027 = _191.u_MvpF * float4((_2582.x - 0.5) * _191.sizeF.x, 0.0, (_2582.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5054 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5027.xy / float2(_5027.w), 1.0)).xy));
                    float4 _5063 = u_CamY.sample(u_CamYSmplr, _5054);
                    float _5064 = _5063.x;
                    float2 _5070 = u_CamC.sample(u_CamCSmplr, _5054).xy - float2(0.5);
                    float _5073 = _5070.y;
                    float _5078 = _5070.x;
                    float2 _2590 = _191.u_Mouth.xy + _2567;
                    float4 _5114 = _191.u_MvpF * float4((_2590.x - 0.5) * _191.sizeF.x, 0.0, (_2590.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5141 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5114.xy / float2(_5114.w), 1.0)).xy));
                    float4 _5150 = u_CamY.sample(u_CamYSmplr, _5141);
                    float _5151 = _5150.x;
                    float2 _5157 = u_CamC.sample(u_CamCSmplr, _5141).xy - float2(0.5);
                    float _5160 = _5157.y;
                    float _5165 = _5157.x;
                    float3 _2593 = ((((fast::clamp(float3(_4803 + (1.401999950408935546875 * _4812), (_4803 - (0.3441359996795654296875 * _4817)) - (0.71413600444793701171875 * _4812), _4803 + (1.77199995517730712890625 * _4817)), float3(0.0), float3(1.0)) + fast::clamp(float3(_4890 + (1.401999950408935546875 * _4899), (_4890 - (0.3441359996795654296875 * _4904)) - (0.71413600444793701171875 * _4899), _4890 + (1.77199995517730712890625 * _4904)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4977 + (1.401999950408935546875 * _4986), (_4977 - (0.3441359996795654296875 * _4991)) - (0.71413600444793701171875 * _4986), _4977 + (1.77199995517730712890625 * _4991)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5064 + (1.401999950408935546875 * _5073), (_5064 - (0.3441359996795654296875 * _5078)) - (0.71413600444793701171875 * _5073), _5064 + (1.77199995517730712890625 * _5078)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5151 + (1.401999950408935546875 * _5160), (_5151 - (0.3441359996795654296875 * _5165)) - (0.71413600444793701171875 * _5160), _5151 + (1.77199995517730712890625 * _5165)), float3(0.0), float3(1.0))) * 0.20000000298023223876953125;
                    float2 _2601 = _191.u_Mouth.xy + float2(0.0, 0.449999988079071044921875 * _191.u_Mouth.w);
                    float2 _2605 = _2601 - _2567;
                    float4 _5201 = _191.u_MvpF * float4((_2605.x - 0.5) * _191.sizeF.x, 0.0, (_2605.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5228 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5201.xy / float2(_5201.w), 1.0)).xy));
                    float4 _5237 = u_CamY.sample(u_CamYSmplr, _5228);
                    float _5238 = _5237.x;
                    float2 _5244 = u_CamC.sample(u_CamCSmplr, _5228).xy - float2(0.5);
                    float _5247 = _5244.y;
                    float _5252 = _5244.x;
                    float2 _2609 = _2601 - _2558;
                    float4 _5288 = _191.u_MvpF * float4((_2609.x - 0.5) * _191.sizeF.x, 0.0, (_2609.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5315 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5288.xy / float2(_5288.w), 1.0)).xy));
                    float4 _5324 = u_CamY.sample(u_CamYSmplr, _5315);
                    float _5325 = _5324.x;
                    float2 _5331 = u_CamC.sample(u_CamCSmplr, _5315).xy - float2(0.5);
                    float _5334 = _5331.y;
                    float _5339 = _5331.x;
                    float2 _2614 = _2601 + _2558;
                    float4 _5375 = _191.u_MvpF * float4((_2614.x - 0.5) * _191.sizeF.x, 0.0, (_2614.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5402 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5375.xy / float2(_5375.w), 1.0)).xy));
                    float4 _5411 = u_CamY.sample(u_CamYSmplr, _5402);
                    float _5412 = _5411.x;
                    float2 _5418 = u_CamC.sample(u_CamCSmplr, _5402).xy - float2(0.5);
                    float _5421 = _5418.y;
                    float _5426 = _5418.x;
                    float2 _2620 = _2601 + _2567;
                    float4 _5462 = _191.u_MvpF * float4((_2620.x - 0.5) * _191.sizeF.x, 0.0, (_2620.y - 0.5) * _191.sizeF.y, 1.0);
                    float2 _5489 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5462.xy / float2(_5462.w), 1.0)).xy));
                    float4 _5498 = u_CamY.sample(u_CamYSmplr, _5489);
                    float _5499 = _5498.x;
                    float2 _5505 = u_CamC.sample(u_CamCSmplr, _5489).xy - float2(0.5);
                    float _5508 = _5505.y;
                    float _5513 = _5505.x;
                    float3 _2623 = (((fast::clamp(float3(_5238 + (1.401999950408935546875 * _5247), (_5238 - (0.3441359996795654296875 * _5252)) - (0.71413600444793701171875 * _5247), _5238 + (1.77199995517730712890625 * _5252)), float3(0.0), float3(1.0)) + fast::clamp(float3(_5325 + (1.401999950408935546875 * _5334), (_5325 - (0.3441359996795654296875 * _5339)) - (0.71413600444793701171875 * _5334), _5325 + (1.77199995517730712890625 * _5339)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5412 + (1.401999950408935546875 * _5421), (_5412 - (0.3441359996795654296875 * _5426)) - (0.71413600444793701171875 * _5421), _5412 + (1.77199995517730712890625 * _5426)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5499 + (1.401999950408935546875 * _5508), (_5499 - (0.3441359996795654296875 * _5513)) - (0.71413600444793701171875 * _5508), _5499 + (1.77199995517730712890625 * _5513)), float3(0.0), float3(1.0))) * 0.25;
                    _6337 = mix(_6306, mix(fast::min(_2593 * 0.699999988079071044921875, _2623 * 0.319999992847442626953125), _2623 * 0.4199999868869781494140625, float3(0.5 * _6312)) / float3(fast::max(_6327, 0.300000011920928955078125)), float3(_6294));
                }
                else
                {
                    _6337 = _6306;
                }
                float3 _6338;
                if (_191.u_Glint.x > 0.0)
                {
                    float _2665 = length((_1808 - _191.u_Mouth.xy) * float2(1.0, _191.sizeF.y / _191.sizeF.x)) / fast::max(_191.u_Mouth.z, 9.9999997473787516355514526367188e-05);
                    float _2673 = 0.5 + (0.5 * cos((2.2000000476837158203125 * _2665) - _191.u_Glint.y));
                    float _2685 = _2673 * (((_2673 * _2673) * smoothstep(0.5, 0.89999997615814208984375, _2665)) * (1.0 - smoothstep(1.60000002384185791015625, 3.599999904632568359375, _2665)));
                    float3 _6339;
                    if (_2685 > 0.00999999977648258209228515625)
                    {
                        float2 _2692 = float2(0.119999997317790985107421875 * _191.u_Mouth.z, 0.0);
                        float2 _2695 = _6187 - _2692;
                        float4 _5549 = _191.u_MvpF * float4((_2695.x - 0.5) * _191.sizeF.x, 0.0, (_2695.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _5576 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5549.xy / float2(_5549.w), 1.0)).xy));
                        float4 _5585 = u_CamY.sample(u_CamYSmplr, _5576);
                        float _5586 = _5585.x;
                        float2 _5592 = u_CamC.sample(u_CamCSmplr, _5576).xy - float2(0.5);
                        float _5595 = _5592.y;
                        float _5600 = _5592.x;
                        float2 _2699 = _6187 + _2692;
                        float4 _5636 = _191.u_MvpF * float4((_2699.x - 0.5) * _191.sizeF.x, 0.0, (_2699.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _5663 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5636.xy / float2(_5636.w), 1.0)).xy));
                        float4 _5672 = u_CamY.sample(u_CamYSmplr, _5663);
                        float _5673 = _5672.x;
                        float2 _5679 = u_CamC.sample(u_CamCSmplr, _5663).xy - float2(0.5);
                        float _5682 = _5679.y;
                        float _5687 = _5679.x;
                        float2 _2704 = _2692.yx;
                        float2 _2705 = _6187 - _2704;
                        float4 _5723 = _191.u_MvpF * float4((_2705.x - 0.5) * _191.sizeF.x, 0.0, (_2705.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _5750 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5723.xy / float2(_5723.w), 1.0)).xy));
                        float4 _5759 = u_CamY.sample(u_CamYSmplr, _5750);
                        float _5760 = _5759.x;
                        float2 _5766 = u_CamC.sample(u_CamCSmplr, _5750).xy - float2(0.5);
                        float _5769 = _5766.y;
                        float _5774 = _5766.x;
                        float2 _2711 = _6187 + _2704;
                        float4 _5810 = _191.u_MvpF * float4((_2711.x - 0.5) * _191.sizeF.x, 0.0, (_2711.y - 0.5) * _191.sizeF.y, 1.0);
                        float2 _5837 = float2(1.0) - abs(float2(1.0) - abs((_3557 * float3(_5810.xy / float2(_5810.w), 1.0)).xy));
                        float4 _5846 = u_CamY.sample(u_CamYSmplr, _5837);
                        float _5847 = _5846.x;
                        float2 _5853 = u_CamC.sample(u_CamCSmplr, _5837).xy - float2(0.5);
                        float _5856 = _5853.y;
                        float _5861 = _5853.x;
                        float3 _2727 = _6337 * (1.0 + ((_191.u_Glint.x * _2685) * smoothstep(0.0199999995529651641845703125, 0.20000000298023223876953125, dot(_6337 - ((((fast::clamp(float3(_5586 + (1.401999950408935546875 * _5595), (_5586 - (0.3441359996795654296875 * _5600)) - (0.71413600444793701171875 * _5595), _5586 + (1.77199995517730712890625 * _5600)), float3(0.0), float3(1.0)) + fast::clamp(float3(_5673 + (1.401999950408935546875 * _5682), (_5673 - (0.3441359996795654296875 * _5687)) - (0.71413600444793701171875 * _5682), _5673 + (1.77199995517730712890625 * _5687)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5760 + (1.401999950408935546875 * _5769), (_5760 - (0.3441359996795654296875 * _5774)) - (0.71413600444793701171875 * _5769), _5760 + (1.77199995517730712890625 * _5774)), float3(0.0), float3(1.0))) + fast::clamp(float3(_5847 + (1.401999950408935546875 * _5856), (_5847 - (0.3441359996795654296875 * _5861)) - (0.71413600444793701171875 * _5856), _5847 + (1.77199995517730712890625 * _5861)), float3(0.0), float3(1.0))) * 0.25), float3(0.33329999446868896484375)))));
                        _6339 = _2727;
                    }
                    else
                    {
                        _6339 = _6337;
                    }
                    _6338 = _6339;
                }
                else
                {
                    _6338 = _6337;
                }
                _1812 = _6156 + (_6338 * _6327);
                _1818 = float2(-_6157.y, _6157.x);
            }
            out.o_Color = float4(((_6156 / float3(float(_1777))) * in.v_Shade) * _1766, _1766);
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
