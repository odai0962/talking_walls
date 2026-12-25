// انكتب لحاله بـ tools/make_ios_shaders.py من assets/shaders/relief.*. ما تعدّل عليه هون.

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
        float3 _153;
        if (_25.u_Move.z > 0.5)
        {
            float3 _152 = _40;
            _152.y = ((in.a_Shape.x * _25.size.z) * _25.u_Move.x) * (1.0 + (_25.u_Move.y * (1.0 - in.a_Shape.y)));
            out.v_Fill = float3(0.0);
            out.v_Shade = 1.0 + ((in.a_Shape.w * _25.u_Move.w) * _25.u_Move.x);
            _153 = mix(_152, (float3x3(_25.headRot[0].xyz, _25.headRot[1].xyz, _25.headRot[2].xyz) * (_152 - _25.neck.xyz)) + _25.neck.xyz, float3(in.a_Shape.y));
        }
        else
        {
            out.v_Fill = float3(in.a_Fill, smoothstep(0.0599999986588954925537109375, 0.2199999988079071044921875, in.a_Shape.x));
            out.v_Shade = 1.0 - ((in.a_Shape.z * 0.4199999868869781494140625) * _25.u_Move.x);
            _153 = _40;
        }
        out.gl_Position = _25.u_Mvp * float4(_153, 1.0);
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
        float4 glint;
    };

    constant bool _3701 = {};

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

    fragment figure_fragment_main_out figure_fragment_main(figure_fragment_main_in in [[stage_in]], constant FigureF& _169 [[buffer(0)]], texture2d<float> u_CamY [[texture(0)]], texture2d<float> u_CamC [[texture(1)]], texture2d<float> u_Mask [[texture(2)]], sampler u_CamYSmplr [[sampler(0)]], sampler u_CamCSmplr [[sampler(1)]], sampler u_MaskSmplr [[sampler(2)]])
    {
        figure_fragment_main_out out = {};
        do
        {
            float2 _1053 = dfdx(in.v_Uv);
            float2 _1056 = dfdy(in.v_Uv);
            float4 _1061 = u_Mask.sample(u_MaskSmplr, in.v_Uv);
            float _1063 = 2.0 * _1061.x;
            if (_169.u_MoveF.z < 0.5)
            {
                float4 _1228 = _169.u_MvpF * float4((in.v_Uv.x - 0.5) * _169.sizeF.x, 0.0, (in.v_Uv.y - 0.5) * _169.sizeF.y, 1.0);
                float3x3 _1237 = float3x3(_169.ndcToUv[0].xyz, _169.ndcToUv[1].xyz, _169.ndcToUv[2].xyz);
                float2 _1255 = float2(1.0) - abs(float2(1.0) - abs((_1237 * float3(_1228.xy / float2(_1228.w), 1.0)).xy));
                float4 _1264 = u_CamY.sample(u_CamYSmplr, _1255);
                float _1265 = _1264.x;
                float4 _1268 = u_CamC.sample(u_CamCSmplr, _1255);
                float2 _1271 = _1268.xy - float2(0.5);
                float _1274 = _1271.y;
                float _1279 = _1271.x;
                float3 _1294 = fast::clamp(float3(_1265 + (1.401999950408935546875 * _1274), (_1265 - (0.3441359996795654296875 * _1279)) - (0.71413600444793701171875 * _1274), _1265 + (1.77199995517730712890625 * _1279)), float3(0.0), float3(1.0));
                float _1082 = fast::min(_1063, 1.0) * in.v_Fill.z;
                float3 _3821;
                if (_1082 > 0.0)
                {
                    float2 _1091 = in.v_Uv + in.v_Fill.xy;
                    float4 _1315 = _169.u_MvpF * float4((_1091.x - 0.5) * _169.sizeF.x, 0.0, (_1091.y - 0.5) * _169.sizeF.y, 1.0);
                    float2 _1342 = float2(1.0) - abs(float2(1.0) - abs((_1237 * float3(_1315.xy / float2(_1315.w), 1.0)).xy));
                    float4 _1351 = u_CamY.sample(u_CamYSmplr, _1342);
                    float _1352 = _1351.x;
                    float2 _1358 = u_CamC.sample(u_CamCSmplr, _1342).xy - float2(0.5);
                    float _1361 = _1358.y;
                    float _1366 = _1358.x;
                    _3821 = mix(_1294, fast::clamp(float3(_1352 + (1.401999950408935546875 * _1361), (_1352 - (0.3441359996795654296875 * _1366)) - (0.71413600444793701171875 * _1361), _1352 + (1.77199995517730712890625 * _1366)), float3(0.0), float3(1.0)), float3(_1082));
                }
                else
                {
                    _3821 = _1294;
                }
                out.o_Color = float4(_3821 * in.v_Shade, 1.0);
                break;
            }
            float _1116 = mix(1.0, fast::max(_1063 - 1.0, 0.0), smoothstep(0.0, 0.119999997317790985107421875, _169.u_MoveF.x));
            if (_1116 < 0.0040000001899898052215576171875)
            {
                discard_fragment();
            }
            float _1390;
            bool _3698;
            do
            {
                _1390 = _169.u_Face.x;
                if (_1390 > 0.0)
                {
                    bool _3696;
                    bool _3699;
                    int _3695 = 0;
                    for (;;)
                    {
                        if (_3695 < 2)
                        {
                            if (all(abs(in.v_Uv - _169.u_Eyes[_3695].xy) < (float2(0.5, 1.2000000476837158203125) * _169.u_Eyes[_3695].zw)))
                            {
                                _3699 = true;
                                _3696 = true;
                                break;
                            }
                            _3695++;
                            continue;
                        }
                        else
                        {
                            _3699 = _3701;
                            _3696 = false;
                            break;
                        }
                    }
                    if (_3696)
                    {
                        _3698 = _3699;
                        break;
                    }
                }
                float2 _1435 = (in.v_Uv - _169.u_Mouth.xy) - float2(0.0, _169.u_Tilt.z * (in.v_Uv.x - _169.u_Mouth.x));
                bool _1438 = _169.u_Face.w > 0.00999999977648258209228515625;
                bool _1448;
                if (_1438)
                {
                    _1448 = abs(_1435.x) < (0.5 * _169.u_Mouth.z);
                }
                else
                {
                    _1448 = _1438;
                }
                bool _1462;
                if (_1448)
                {
                    _1462 = abs(_1435.y) < ((1.2999999523162841796875 * _169.u_Mouth.w) + abs(_169.u_Tilt.w));
                }
                else
                {
                    _1462 = _1448;
                }
                _3698 = _1462;
                break;
            } while(false);
            int _1127 = _3698 ? 4 : 1;
            float3 _3703;
            float2 _3704;
            _3704 = select(float2(0.125, 0.375), float2(0.0), bool2(_1127 == 1));
            _3703 = float3(0.0);
            float3 _1162;
            float2 _1168;
            for (int _3702 = 0; _3702 < _1127; _3704 = _1168, _3703 = _1162, _3702++)
            {
                float2 _1158 = (in.v_Uv + (_1053 * _3704.x)) + (_1056 * _3704.y);
                float2 _3706;
                float _3712;
                float _3718;
                float _3725;
                float _3732;
                float _3743;
                _3743 = 0.0;
                _3732 = 0.0;
                _3725 = 0.0;
                _3718 = 0.0;
                _3712 = 1.0;
                _3706 = _1158;
                float2 _3822;
                float _3826;
                float _3830;
                float _3837;
                float _3843;
                float _3848;
                for (int _3705 = 0; _3705 < 2; _3743 = _3848, _3732 = _3843, _3725 = _3837, _3718 = _3830, _3712 = _3826, _3706 = _3822, _3705++)
                {
                    if (_169.u_Eyes[_3705].z <= 0.0)
                    {
                        _3848 = _3743;
                        _3843 = _3732;
                        _3837 = _3725;
                        _3830 = _3718;
                        _3826 = _3712;
                        _3822 = _3706;
                        continue;
                    }
                    bool _1523 = _3705 == 0;
                    float _3806;
                    if (_1523)
                    {
                        _3806 = _169.u_Tilt.x;
                    }
                    else
                    {
                        _3806 = _169.u_Tilt.y;
                    }
                    float4 _3808;
                    do
                    {
                        float4 _1837 = float4(_3706, 0.0, 1.0);
                        float _1840 = _169.u_Eyes[_3705].z * 0.5;
                        float _1843 = _169.u_Eyes[_3705].w * 0.5;
                        float _1848 = _3706.x - _169.u_Eyes[_3705].x;
                        float _1850 = _1848 / _1840;
                        if (abs(_1850) >= 1.0)
                        {
                            _3808 = _1837;
                            break;
                        }
                        float _1869 = (_3706.y - (_3806 * _1848)) - _169.u_Eyes[_3705].y;
                        float _1873 = 1.0 - (_1850 * _1850);
                        float _1874 = sqrt(_1873);
                        float _1878 = (_169.u_Eyes[_3705].w * (-0.425000011920928955078125)) * _1874;
                        float _1884 = _1878 - ((_169.u_Eyes[_3705].w * 0.625) * _1874);
                        float _1887 = _1843 * _1874;
                        float _1892 = mix(_1878, _1887, _1390);
                        if ((_1869 <= _1884) || (_1869 >= _1887))
                        {
                            _3808 = _1837;
                            break;
                        }
                        if (_1869 < _1892)
                        {
                            float _1910 = (_169.u_Eyes[_3705].w * 0.20999999344348907470703125) * _1874;
                            float _1913 = _1892 - _1869;
                            float _1924 = fast::clamp((_1869 - _1884) / fast::max((_1892 - _1910) - _1884, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                            float _3807;
                            if (_1913 < _1910)
                            {
                                _3807 = _1878 - _1913;
                            }
                            else
                            {
                                _3807 = mix(_1884, _1878 - _1910, _1924);
                            }
                            float _1952 = (_1390 * smoothstep(0.0, 0.25, _1924)) * smoothstep(_1910 * 0.60000002384185791015625, _1910 * 1.39999997615814208984375, _1913);
                            _3808 = float4(_3706.x, (_3706.y + _3807) - _1869, (0.039999999105930328369140625 * _169.u_Eyes[_3705].z) * _1952, 1.0 + (((0.1599999964237213134765625 * _1952) * _1874) * sin(3.1415927410125732421875 * _1924)));
                            break;
                        }
                        float _1979 = _1869 / _1843;
                        float _1988 = fast::clamp(_1873 - (_1979 * _1979), 0.0, 1.0);
                        _3808 = float4(_3706 - (float2((_169.u_Face.y * 0.17000000178813934326171875) * _1840, (_169.u_Face.z * 0.119999997317790985107421875) * _1843) * (_1988 * (2.0 - _1988))), 0.0, 1.0 - ((0.300000011920928955078125 * _1390) * (1.0 - smoothstep(0.0, _169.u_Eyes[_3705].w * 0.17499999701976776123046875, _1869 - _1892))));
                        break;
                    } while(false);
                    bool _1544 = _3808.z > 0.0;
                    float _3838;
                    float _3844;
                    float _3849;
                    if (_1544)
                    {
                        float _3815;
                        if (_1523)
                        {
                            _3815 = _169.u_Tilt.x;
                        }
                        else
                        {
                            _3815 = _169.u_Tilt.y;
                        }
                        _3849 = _3808.z / (0.039999999105930328369140625 * _169.u_Eyes[_3705].z);
                        _3844 = ((_169.glint.z > 0.0) ? _169.glint.z : 1.35000002384185791015625) * _169.u_Eyes[_3705].w;
                        _3838 = _3815;
                    }
                    else
                    {
                        _3849 = _3743;
                        _3844 = _3732;
                        _3838 = _3725;
                    }
                    _3848 = _3849;
                    _3843 = _3844;
                    _3837 = _3838;
                    _3830 = _1544 ? _3808.z : _3718;
                    _3826 = _3712 * _3808.w;
                    _3822 = _3808.xy;
                }
                float2 _3715;
                float _3717;
                float _3724;
                float _3731;
                float _3760;
                if (_169.u_Mouth.z > 0.0)
                {
                    float3 _3709;
                    do
                    {
                        float _2053 = 1.60000002384185791015625 * _169.u_Mouth.w;
                        float _2055 = 5.0 * _169.u_Mouth.w;
                        float _2060 = _3706.x - _169.u_Mouth.x;
                        float _2062 = _2060 / (_169.u_Mouth.z * 0.5);
                        float _2081 = ((_3706.y - (_169.u_Tilt.z * _2060)) - ((_169.u_Tilt.w * _2062) * _2062)) - _169.u_Mouth.y;
                        bool _2084 = abs(_2062) >= 1.5;
                        bool _2092;
                        if (!_2084)
                        {
                            _2092 = _2081 < (_169.u_Mouth.w * (-1.60000002384185791015625));
                        }
                        else
                        {
                            _2092 = _2084;
                        }
                        if (_2092 || (_2081 > _2055))
                        {
                            _3709 = float3(_3706, 0.0);
                            break;
                        }
                        float _2107 = fast::max(0.0, 1.0 - (_2062 * _2062));
                        float _2119 = (_169.u_Face.w * _169.u_Mouth.w) * _2107;
                        float _2121 = 0.14000000059604644775390625 * _2119;
                        float _2124 = _2119 * (-0.14000000059604644775390625);
                        if ((_2081 >= _2124) && (_2081 < _2119))
                        {
                            _3709 = float3(_169.u_Mouth.xy, fast::clamp((_2081 + _2121) / fast::max(_2119 + _2121, 9.9999999747524270787835121154785e-07), 0.001000000047497451305389404296875, 1.0));
                            break;
                        }
                        bool _2147 = _2081 < 0.0;
                        float _3707;
                        if (_2147)
                        {
                            _3707 = _2124 - _2081;
                        }
                        else
                        {
                            _3707 = _2081 - _2119;
                        }
                        float _3708;
                        if (_2147)
                        {
                            _3708 = (_169.u_Mouth.w * (-1.60000002384185791015625)) + (((_2081 + _2053) * _2053) / fast::max(_2053 - _2121, 9.9999999747524270787835121154785e-07));
                        }
                        else
                        {
                            float _2197 = fast::clamp((_2081 - _2119) / fast::max(_2055 - _2119, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                            float _2210 = 1.0 - _2197;
                            _3708 = fast::max(_2081 - ((((mix(_2107, (1.0 + cos(_2062 * 2.094395160675048828125)) * 0.425000011920928955078125, smoothstep(0.0, 0.3499999940395355224609375, _2197)) * _169.u_Face.w) * _169.u_Mouth.w) * _2210) * _2210), 0.0);
                        }
                        _3709 = float3(_3706.x, (_3706.y + _3708) - _2081, -((0.5 * fast::min(1.0, (5.0 * _2119) / _169.u_Mouth.w)) * (1.0 - smoothstep(0.0, 0.319999992847442626953125 * _169.u_Mouth.w, _3707))));
                        break;
                    } while(false);
                    bool _1599 = _3709.z > 0.0;
                    float _3719;
                    float _3761;
                    if (_1599)
                    {
                        _3761 = _3712 * (mix(0.62000000476837158203125, 0.4000000059604644775390625, smoothstep(0.0, 0.300000011920928955078125, _3709.z)) + (0.1500000059604644775390625 * smoothstep(0.60000002384185791015625, 1.0, _3709.z)));
                        _3719 = 0.070000000298023223876953125 * _169.u_Mouth.z;
                    }
                    else
                    {
                        _3761 = _3712 * (1.0 + _3709.z);
                        _3719 = _3718;
                    }
                    _3760 = _3761;
                    _3731 = _1599 ? 0.0 : _3732;
                    _3724 = _1599 ? _169.u_Tilt.z : _3725;
                    _3717 = _3719;
                    _3715 = _3709.xy;
                }
                else
                {
                    _3760 = _3712;
                    _3731 = _3732;
                    _3724 = _3725;
                    _3717 = _3718;
                    _3715 = _3706;
                }
                float4 _2253 = _169.u_MvpF * float4((_3715.x - 0.5) * _169.sizeF.x, 0.0, (_3715.y - 0.5) * _169.sizeF.y, 1.0);
                float3x3 _2262 = float3x3(_169.ndcToUv[0].xyz, _169.ndcToUv[1].xyz, _169.ndcToUv[2].xyz);
                float2 _2280 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2253.xy / float2(_2253.w), 1.0)).xy));
                float4 _2289 = u_CamY.sample(u_CamYSmplr, _2280);
                float _2290 = _2289.x;
                float4 _2293 = u_CamC.sample(u_CamCSmplr, _2280);
                float2 _2296 = _2293.xy - float2(0.5);
                float _2299 = _2296.y;
                float _2304 = _2296.x;
                float3 _2319 = fast::clamp(float3(_2290 + (1.401999950408935546875 * _2299), (_2290 - (0.3441359996795654296875 * _2304)) - (0.71413600444793701171875 * _2299), _2290 + (1.77199995517730712890625 * _2304)), float3(0.0), float3(1.0));
                float3 _3753;
                if (_3717 > 0.0)
                {
                    float2 _1634 = float2(_3717, _3717 * _3724);
                    float2 _1638 = _1634 * 2.0;
                    float2 _1639 = _3715 - _1638;
                    float4 _2340 = _169.u_MvpF * float4((_1639.x - 0.5) * _169.sizeF.x, 0.0, (_1639.y - 0.5) * _169.sizeF.y, 1.0);
                    float2 _2367 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2340.xy / float2(_2340.w), 1.0)).xy));
                    float4 _2376 = u_CamY.sample(u_CamYSmplr, _2367);
                    float _2377 = _2376.x;
                    float2 _2383 = u_CamC.sample(u_CamCSmplr, _2367).xy - float2(0.5);
                    float _2386 = _2383.y;
                    float _2391 = _2383.x;
                    float2 _1644 = _3715 - _1634;
                    float4 _2427 = _169.u_MvpF * float4((_1644.x - 0.5) * _169.sizeF.x, 0.0, (_1644.y - 0.5) * _169.sizeF.y, 1.0);
                    float2 _2454 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2427.xy / float2(_2427.w), 1.0)).xy));
                    float4 _2463 = u_CamY.sample(u_CamYSmplr, _2454);
                    float _2464 = _2463.x;
                    float2 _2470 = u_CamC.sample(u_CamCSmplr, _2454).xy - float2(0.5);
                    float _2473 = _2470.y;
                    float _2478 = _2470.x;
                    float2 _1649 = _3715 + _1634;
                    float4 _2514 = _169.u_MvpF * float4((_1649.x - 0.5) * _169.sizeF.x, 0.0, (_1649.y - 0.5) * _169.sizeF.y, 1.0);
                    float2 _2541 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2514.xy / float2(_2514.w), 1.0)).xy));
                    float4 _2550 = u_CamY.sample(u_CamYSmplr, _2541);
                    float _2551 = _2550.x;
                    float2 _2557 = u_CamC.sample(u_CamCSmplr, _2541).xy - float2(0.5);
                    float _2560 = _2557.y;
                    float _2565 = _2557.x;
                    float2 _1655 = _3715 + _1638;
                    float4 _2601 = _169.u_MvpF * float4((_1655.x - 0.5) * _169.sizeF.x, 0.0, (_1655.y - 0.5) * _169.sizeF.y, 1.0);
                    float2 _2628 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2601.xy / float2(_2601.w), 1.0)).xy));
                    float4 _2637 = u_CamY.sample(u_CamYSmplr, _2628);
                    float _2638 = _2637.x;
                    float2 _2644 = u_CamC.sample(u_CamCSmplr, _2628).xy - float2(0.5);
                    float _2647 = _2644.y;
                    float _2652 = _2644.x;
                    float3 _1658 = ((((_2319 + fast::clamp(float3(_2377 + (1.401999950408935546875 * _2386), (_2377 - (0.3441359996795654296875 * _2391)) - (0.71413600444793701171875 * _2386), _2377 + (1.77199995517730712890625 * _2391)), float3(0.0), float3(1.0))) + fast::clamp(float3(_2464 + (1.401999950408935546875 * _2473), (_2464 - (0.3441359996795654296875 * _2478)) - (0.71413600444793701171875 * _2473), _2464 + (1.77199995517730712890625 * _2478)), float3(0.0), float3(1.0))) + fast::clamp(float3(_2551 + (1.401999950408935546875 * _2560), (_2551 - (0.3441359996795654296875 * _2565)) - (0.71413600444793701171875 * _2560), _2551 + (1.77199995517730712890625 * _2565)), float3(0.0), float3(1.0))) + fast::clamp(float3(_2638 + (1.401999950408935546875 * _2647), (_2638 - (0.3441359996795654296875 * _2652)) - (0.71413600444793701171875 * _2647), _2638 + (1.77199995517730712890625 * _2652)), float3(0.0), float3(1.0))) * 0.20000000298023223876953125;
                    bool _1660 = _3731 > 0.0;
                    bool _1666;
                    if (_1660)
                    {
                        _1666 = _169.glint.z > 0.0;
                    }
                    else
                    {
                        _1666 = _1660;
                    }
                    float3 _3754;
                    if (_1666)
                    {
                        float2 _1672 = _1158 + float2(0.0, _3731);
                        float4 _2688 = _169.u_MvpF * float4((_1672.x - 0.5) * _169.sizeF.x, 0.0, (_1672.y - 0.5) * _169.sizeF.y, 1.0);
                        float2 _2715 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2688.xy / float2(_2688.w), 1.0)).xy));
                        float4 _2724 = u_CamY.sample(u_CamYSmplr, _2715);
                        float _2725 = _2724.x;
                        float2 _2731 = u_CamC.sample(u_CamCSmplr, _2715).xy - float2(0.5);
                        float _2734 = _2731.y;
                        float _2739 = _2731.x;
                        _3754 = mix(_1658, fast::clamp(float3(_2725 + (1.401999950408935546875 * _2734), (_2725 - (0.3441359996795654296875 * _2739)) - (0.71413600444793701171875 * _2734), _2725 + (1.77199995517730712890625 * _2739)), float3(0.0), float3(1.0)) * 0.7799999713897705078125, float3(_3743));
                    }
                    else
                    {
                        float3 _3755;
                        if (_1660)
                        {
                            float2 _1685 = _1158 + float2(0.0, _3731);
                            float2 _1688 = float2(0.300000011920928955078125 * _3717, 0.0);
                            float4 _2775 = _169.u_MvpF * float4((_1685.x - 0.5) * _169.sizeF.x, 0.0, (_1685.y - 0.5) * _169.sizeF.y, 1.0);
                            float2 _2802 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2775.xy / float2(_2775.w), 1.0)).xy));
                            float4 _2811 = u_CamY.sample(u_CamYSmplr, _2802);
                            float _2812 = _2811.x;
                            float2 _2818 = u_CamC.sample(u_CamCSmplr, _2802).xy - float2(0.5);
                            float _2821 = _2818.y;
                            float _2826 = _2818.x;
                            float2 _1693 = _1685 - _1688;
                            float4 _2862 = _169.u_MvpF * float4((_1693.x - 0.5) * _169.sizeF.x, 0.0, (_1693.y - 0.5) * _169.sizeF.y, 1.0);
                            float2 _2889 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2862.xy / float2(_2862.w), 1.0)).xy));
                            float4 _2898 = u_CamY.sample(u_CamYSmplr, _2889);
                            float _2899 = _2898.x;
                            float2 _2905 = u_CamC.sample(u_CamCSmplr, _2889).xy - float2(0.5);
                            float _2908 = _2905.y;
                            float _2913 = _2905.x;
                            float2 _1697 = _1685 + _1688;
                            float4 _2949 = _169.u_MvpF * float4((_1697.x - 0.5) * _169.sizeF.x, 0.0, (_1697.y - 0.5) * _169.sizeF.y, 1.0);
                            float2 _2976 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_2949.xy / float2(_2949.w), 1.0)).xy));
                            float4 _2985 = u_CamY.sample(u_CamYSmplr, _2976);
                            float _2986 = _2985.x;
                            float2 _2992 = u_CamC.sample(u_CamCSmplr, _2976).xy - float2(0.5);
                            float _2995 = _2992.y;
                            float _3000 = _2992.x;
                            float2 _1702 = _1688.yx;
                            float2 _1703 = _1685 - _1702;
                            float4 _3036 = _169.u_MvpF * float4((_1703.x - 0.5) * _169.sizeF.x, 0.0, (_1703.y - 0.5) * _169.sizeF.y, 1.0);
                            float2 _3063 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_3036.xy / float2(_3036.w), 1.0)).xy));
                            float4 _3072 = u_CamY.sample(u_CamYSmplr, _3063);
                            float _3073 = _3072.x;
                            float2 _3079 = u_CamC.sample(u_CamCSmplr, _3063).xy - float2(0.5);
                            float _3082 = _3079.y;
                            float _3087 = _3079.x;
                            float2 _1709 = _1685 + _1702;
                            float4 _3123 = _169.u_MvpF * float4((_1709.x - 0.5) * _169.sizeF.x, 0.0, (_1709.y - 0.5) * _169.sizeF.y, 1.0);
                            float2 _3150 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_3123.xy / float2(_3123.w), 1.0)).xy));
                            float4 _3159 = u_CamY.sample(u_CamYSmplr, _3150);
                            float _3160 = _3159.x;
                            float2 _3166 = u_CamC.sample(u_CamCSmplr, _3150).xy - float2(0.5);
                            float _3169 = _3166.y;
                            float _3174 = _3166.x;
                            float3 _1715 = _1658 + (fast::clamp(float3(_2812 + (1.401999950408935546875 * _2821), (_2812 - (0.3441359996795654296875 * _2826)) - (0.71413600444793701171875 * _2821), _2812 + (1.77199995517730712890625 * _2826)), float3(0.0), float3(1.0)) - ((((fast::clamp(float3(_2899 + (1.401999950408935546875 * _2908), (_2899 - (0.3441359996795654296875 * _2913)) - (0.71413600444793701171875 * _2908), _2899 + (1.77199995517730712890625 * _2913)), float3(0.0), float3(1.0)) + fast::clamp(float3(_2986 + (1.401999950408935546875 * _2995), (_2986 - (0.3441359996795654296875 * _3000)) - (0.71413600444793701171875 * _2995), _2986 + (1.77199995517730712890625 * _3000)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3073 + (1.401999950408935546875 * _3082), (_3073 - (0.3441359996795654296875 * _3087)) - (0.71413600444793701171875 * _3082), _3073 + (1.77199995517730712890625 * _3087)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3160 + (1.401999950408935546875 * _3169), (_3160 - (0.3441359996795654296875 * _3174)) - (0.71413600444793701171875 * _3169), _3160 + (1.77199995517730712890625 * _3174)), float3(0.0), float3(1.0))) * 0.25));
                            _3755 = fast::max(_1715, float3(0.0));
                        }
                        else
                        {
                            _3755 = _1658;
                        }
                        _3754 = _3755;
                    }
                    _3753 = _3754;
                }
                else
                {
                    _3753 = _2319;
                }
                float3 _3756;
                if (_169.glint.x > 0.0)
                {
                    float _1742 = length((_1158 - _169.u_Mouth.xy) * float2(1.0, _169.sizeF.y / _169.sizeF.x)) / fast::max(_169.u_Mouth.z, 9.9999997473787516355514526367188e-05);
                    float _1750 = 0.5 + (0.5 * cos((2.2000000476837158203125 * _1742) - _169.glint.y));
                    float _1762 = _1750 * (((_1750 * _1750) * smoothstep(0.5, 0.89999997615814208984375, _1742)) * (1.0 - smoothstep(1.60000002384185791015625, 3.599999904632568359375, _1742)));
                    float3 _3757;
                    if (_1762 > 0.00999999977648258209228515625)
                    {
                        float2 _1769 = float2(0.119999997317790985107421875 * _169.u_Mouth.z, 0.0);
                        float2 _1772 = _3715 - _1769;
                        float4 _3210 = _169.u_MvpF * float4((_1772.x - 0.5) * _169.sizeF.x, 0.0, (_1772.y - 0.5) * _169.sizeF.y, 1.0);
                        float2 _3237 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_3210.xy / float2(_3210.w), 1.0)).xy));
                        float4 _3246 = u_CamY.sample(u_CamYSmplr, _3237);
                        float _3247 = _3246.x;
                        float2 _3253 = u_CamC.sample(u_CamCSmplr, _3237).xy - float2(0.5);
                        float _3256 = _3253.y;
                        float _3261 = _3253.x;
                        float2 _1776 = _3715 + _1769;
                        float4 _3297 = _169.u_MvpF * float4((_1776.x - 0.5) * _169.sizeF.x, 0.0, (_1776.y - 0.5) * _169.sizeF.y, 1.0);
                        float2 _3324 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_3297.xy / float2(_3297.w), 1.0)).xy));
                        float4 _3333 = u_CamY.sample(u_CamYSmplr, _3324);
                        float _3334 = _3333.x;
                        float2 _3340 = u_CamC.sample(u_CamCSmplr, _3324).xy - float2(0.5);
                        float _3343 = _3340.y;
                        float _3348 = _3340.x;
                        float2 _1781 = _1769.yx;
                        float2 _1782 = _3715 - _1781;
                        float4 _3384 = _169.u_MvpF * float4((_1782.x - 0.5) * _169.sizeF.x, 0.0, (_1782.y - 0.5) * _169.sizeF.y, 1.0);
                        float2 _3411 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_3384.xy / float2(_3384.w), 1.0)).xy));
                        float4 _3420 = u_CamY.sample(u_CamYSmplr, _3411);
                        float _3421 = _3420.x;
                        float2 _3427 = u_CamC.sample(u_CamCSmplr, _3411).xy - float2(0.5);
                        float _3430 = _3427.y;
                        float _3435 = _3427.x;
                        float2 _1788 = _3715 + _1781;
                        float4 _3471 = _169.u_MvpF * float4((_1788.x - 0.5) * _169.sizeF.x, 0.0, (_1788.y - 0.5) * _169.sizeF.y, 1.0);
                        float2 _3498 = float2(1.0) - abs(float2(1.0) - abs((_2262 * float3(_3471.xy / float2(_3471.w), 1.0)).xy));
                        float4 _3507 = u_CamY.sample(u_CamYSmplr, _3498);
                        float _3508 = _3507.x;
                        float2 _3514 = u_CamC.sample(u_CamCSmplr, _3498).xy - float2(0.5);
                        float _3517 = _3514.y;
                        float _3522 = _3514.x;
                        float3 _1804 = _3753 * (1.0 + ((_169.glint.x * _1762) * smoothstep(0.0199999995529651641845703125, 0.20000000298023223876953125, dot(_3753 - ((((fast::clamp(float3(_3247 + (1.401999950408935546875 * _3256), (_3247 - (0.3441359996795654296875 * _3261)) - (0.71413600444793701171875 * _3256), _3247 + (1.77199995517730712890625 * _3261)), float3(0.0), float3(1.0)) + fast::clamp(float3(_3334 + (1.401999950408935546875 * _3343), (_3334 - (0.3441359996795654296875 * _3348)) - (0.71413600444793701171875 * _3343), _3334 + (1.77199995517730712890625 * _3348)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3421 + (1.401999950408935546875 * _3430), (_3421 - (0.3441359996795654296875 * _3435)) - (0.71413600444793701171875 * _3430), _3421 + (1.77199995517730712890625 * _3435)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3508 + (1.401999950408935546875 * _3517), (_3508 - (0.3441359996795654296875 * _3522)) - (0.71413600444793701171875 * _3517), _3508 + (1.77199995517730712890625 * _3522)), float3(0.0), float3(1.0))) * 0.25), float3(0.33329999446868896484375)))));
                        _3757 = _1804;
                    }
                    else
                    {
                        _3757 = _3753;
                    }
                    _3756 = _3757;
                }
                else
                {
                    _3756 = _3753;
                }
                _1162 = _3703 + (_3756 * _3760);
                _1168 = float2(-_3704.y, _3704.x);
            }
            out.o_Color = float4(((_3703 / float3(float(_1127))) * in.v_Shade) * _1116, _1116);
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
}
