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

    constant bool _4878 = {};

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

    fragment figure_fragment_main_out figure_fragment_main(figure_fragment_main_in in [[stage_in]], constant FigureF& _189 [[buffer(0)]], texture2d<float> u_CamY [[texture(0)]], texture2d<float> u_CamC [[texture(1)]], texture2d<float> u_Mask [[texture(2)]], sampler u_CamYSmplr [[sampler(0)]], sampler u_CamCSmplr [[sampler(1)]], sampler u_MaskSmplr [[sampler(2)]])
    {
        figure_fragment_main_out out = {};
        do
        {
            float2 _1534 = dfdx(in.v_Uv);
            float2 _1537 = dfdy(in.v_Uv);
            float4 _1542 = u_Mask.sample(u_MaskSmplr, in.v_Uv);
            float _1544 = 2.0 * _1542.x;
            if (_189.u_MoveF.z < 0.5)
            {
                float4 _1713 = _189.u_MvpF * float4((in.v_Uv.x - 0.5) * _189.sizeF.x, 0.0, (in.v_Uv.y - 0.5) * _189.sizeF.y, 1.0);
                float3x3 _1722 = float3x3(_189.ndcToUv[0].xyz, _189.ndcToUv[1].xyz, _189.ndcToUv[2].xyz);
                float2 _1740 = float2(1.0) - abs(float2(1.0) - abs((_1722 * float3(_1713.xy / float2(_1713.w), 1.0)).xy));
                float4 _1749 = u_CamY.sample(u_CamYSmplr, _1740);
                float _1750 = _1749.x;
                float4 _1753 = u_CamC.sample(u_CamCSmplr, _1740);
                float2 _1756 = _1753.xy - float2(0.5);
                float _1759 = _1756.y;
                float _1764 = _1756.x;
                float3 _1779 = fast::clamp(float3(_1750 + (1.401999950408935546875 * _1759), (_1750 - (0.3441359996795654296875 * _1764)) - (0.71413600444793701171875 * _1759), _1750 + (1.77199995517730712890625 * _1764)), float3(0.0), float3(1.0));
                float _1563 = fast::min(_1544, 1.0) * in.v_Fill.z;
                float3 _5107;
                if (_1563 > 0.0)
                {
                    float2 _1572 = in.v_Uv + in.v_Fill.xy;
                    float4 _1800 = _189.u_MvpF * float4((_1572.x - 0.5) * _189.sizeF.x, 0.0, (_1572.y - 0.5) * _189.sizeF.y, 1.0);
                    float2 _1827 = float2(1.0) - abs(float2(1.0) - abs((_1722 * float3(_1800.xy / float2(_1800.w), 1.0)).xy));
                    float4 _1836 = u_CamY.sample(u_CamYSmplr, _1827);
                    float _1837 = _1836.x;
                    float2 _1843 = u_CamC.sample(u_CamCSmplr, _1827).xy - float2(0.5);
                    float _1846 = _1843.y;
                    float _1851 = _1843.x;
                    _5107 = mix(_1779, fast::clamp(float3(_1837 + (1.401999950408935546875 * _1846), (_1837 - (0.3441359996795654296875 * _1851)) - (0.71413600444793701171875 * _1846), _1837 + (1.77199995517730712890625 * _1851)), float3(0.0), float3(1.0)), float3(_1563));
                }
                else
                {
                    _5107 = _1779;
                }
                out.o_Color = float4(_5107 * in.v_Shade, 1.0);
                break;
            }
            float _1597 = mix(1.0, fast::max(_1544 - 1.0, 0.0), smoothstep(0.0, 0.119999997317790985107421875, _189.u_MoveF.x));
            if (_1597 < 0.0040000001899898052215576171875)
            {
                discard_fragment();
            }
            float _1875;
            bool _4874;
            do
            {
                _1875 = _189.u_Face.x;
                bool _1876 = _1875 > 0.0;
                bool _1894;
                if (!_1876)
                {
                    bool _1881 = _189.u_Iris[0].z > 0.0;
                    bool _1892;
                    if (_1881)
                    {
                        _1892 = (abs(_189.u_Face.y) + abs(_189.u_Face.z)) > 0.001000000047497451305389404296875;
                    }
                    else
                    {
                        _1892 = _1881;
                    }
                    _1894 = _1892;
                }
                else
                {
                    _1894 = _1876;
                }
                if (_1894)
                {
                    bool _4870;
                    bool _4875;
                    int _4869 = 0;
                    for (;;)
                    {
                        if (_4869 < 2)
                        {
                            if (all(abs(in.v_Uv - _189.u_Eyes[_4869].xy) < (float2(0.5, 1.2000000476837158203125) * _189.u_Eyes[_4869].zw)))
                            {
                                _4875 = true;
                                _4870 = true;
                                break;
                            }
                            _4869++;
                            continue;
                        }
                        else
                        {
                            _4875 = _4878;
                            _4870 = false;
                            break;
                        }
                    }
                    if (_4870)
                    {
                        _4874 = _4875;
                        break;
                    }
                }
                float2 _1938 = (in.v_Uv - _189.u_Mouth.xy) - float2(0.0, _189.u_Tilt.z * (in.v_Uv.x - _189.u_Mouth.x));
                bool _1941 = _189.u_Face.w > 0.00999999977648258209228515625;
                bool _1955;
                if (_1941)
                {
                    _1955 = abs(_1938.x) < ((0.5 * _189.u_Mouth.z) * (1.0 + _189.u_Glint.w));
                }
                else
                {
                    _1955 = _1941;
                }
                bool _1973;
                if (_1955)
                {
                    _1973 = abs(_1938.y) < ((1.2999999523162841796875 * _189.u_Mouth.w) + (abs(_189.u_Tilt.w) * (1.0 + _189.u_Glint.w)));
                }
                else
                {
                    _1973 = _1955;
                }
                _4874 = _1973;
                break;
            } while(false);
            int _1608 = _4874 ? 4 : 1;
            float3 _4881;
            float2 _4882;
            _4882 = select(float2(0.125, 0.375), float2(0.0), bool2(_1608 == 1));
            _4881 = float3(0.0);
            float3 _1643;
            float2 _1649;
            for (int _4880 = 0; _4880 < _1608; _4882 = _1649, _4881 = _1643, _4880++)
            {
                float2 _1639 = (in.v_Uv + (_1534 * _4882.x)) + (_1537 * _4882.y);
                float2 _4885;
                float _4892;
                float4 _4914;
                float2 _4928;
                float _4943;
                float _4958;
                float _4975;
                float _4994;
                _4994 = 0.0;
                _4975 = 0.0;
                _4958 = 0.0;
                _4943 = 0.0;
                _4928 = _1639;
                _4914 = float4(0.0);
                _4892 = 1.0;
                _4885 = _1639;
                float2 _5108;
                float _5113;
                float4 _5117;
                float2 _5126;
                float _5135;
                float _5144;
                float _5152;
                float _5159;
                for (int _4883 = 0; _4883 < 2; _4994 = _5159, _4975 = _5152, _4958 = _5144, _4943 = _5135, _4928 = _5126, _4914 = _5117, _4892 = _5113, _4885 = _5108, _4883++)
                {
                    if (_189.u_Eyes[_4883].z <= 0.0)
                    {
                        _5159 = _4994;
                        _5152 = _4975;
                        _5144 = _4958;
                        _5135 = _4943;
                        _5126 = _4928;
                        _5117 = _4914;
                        _5113 = _4892;
                        _5108 = _4885;
                        continue;
                    }
                    bool _2049 = _4883 == 0;
                    float _5088;
                    if (_2049)
                    {
                        _5088 = _189.u_Tilt.x;
                    }
                    else
                    {
                        _5088 = _189.u_Tilt.y;
                    }
                    float _2480;
                    float _2488;
                    bool _2060 = _189.u_Iris[_4883].z > 0.0;
                    float4 _5090;
                    do
                    {
                        float4 _2478 = float4(_4885, 0.0, 1.0);
                        _2480 = _189.u_Eyes[_4883].z;
                        float _2481 = _2480 * 0.5;
                        float _2484 = _189.u_Eyes[_4883].w * 0.5;
                        _2488 = _189.u_Eyes[_4883].x;
                        float _2489 = _4885.x - _2488;
                        float _2491 = _2489 / _2481;
                        if (abs(_2491) >= 1.0)
                        {
                            _5090 = _2478;
                            break;
                        }
                        float _2510 = (_4885.y - (_5088 * _2489)) - _189.u_Eyes[_4883].y;
                        float _2514 = 1.0 - (_2491 * _2491);
                        float _2515 = sqrt(_2514);
                        float _2519 = (_189.u_Eyes[_4883].w * (-0.425000011920928955078125)) * _2515;
                        float _2525 = _2519 - ((_189.u_Eyes[_4883].w * 0.625) * _2515);
                        float _2528 = _2484 * _2515;
                        float _2533 = mix(_2519, _2528, _1875);
                        if ((_2510 <= _2525) || (_2510 >= _2528))
                        {
                            _5090 = _2478;
                            break;
                        }
                        if (_2510 < _2533)
                        {
                            float _2551 = (_189.u_Eyes[_4883].w * 0.20999999344348907470703125) * _2515;
                            float _2554 = _2533 - _2510;
                            float _2565 = fast::clamp((_2510 - _2525) / fast::max((_2533 - _2551) - _2525, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                            float _5089;
                            if (_2554 < _2551)
                            {
                                _5089 = _2519 - _2554;
                            }
                            else
                            {
                                _5089 = mix(_2525, _2519 - _2551, _2565);
                            }
                            float _2593 = (_1875 * smoothstep(0.0, 0.25, _2565)) * smoothstep(_2551 * 0.60000002384185791015625, _2551 * 1.39999997615814208984375, _2554);
                            _5090 = float4(_4885.x, (_4885.y + _5089) - _2510, ((0.039999999105930328369140625 * _2480) * _2593) * _1875, 1.0 + (((0.1599999964237213134765625 * _2593) * _2515) * sin(3.1415927410125732421875 * _2565)));
                            break;
                        }
                        float _2623 = _2510 / _2484;
                        float _2632 = fast::clamp(_2514 - (_2623 * _2623), 0.0, 1.0);
                        float _2648 = 1.0 - ((0.300000011920928955078125 * _1875) * (1.0 - smoothstep(0.0, _189.u_Eyes[_4883].w * 0.17499999701976776123046875, _2510 - _2533)));
                        if (_2060)
                        {
                            _5090 = float4(_4885, 0.0, _2648);
                            break;
                        }
                        _5090 = float4(_4885 - (float2((_189.u_Face.y * 0.17000000178813934326171875) * _2481, (_189.u_Face.z * 0.119999997317790985107421875) * _2484) * (_2632 * (2.0 - _2632))), 0.0, _2648);
                        break;
                    } while(false);
                    bool _2088;
                    if (_2060)
                    {
                        _2088 = all(abs(_5090.xy - _189.u_Eyes[_4883].xy) < (_189.u_Eyes[_4883].zw * 0.699999988079071044921875));
                    }
                    else
                    {
                        _2088 = _2060;
                    }
                    float4 _5119;
                    float2 _5128;
                    if (_2088)
                    {
                        float _2692 = 0.5 * _189.u_Iris[_4883].z;
                        float _2698 = 0.5 * _2480;
                        float _2724 = _189.u_Face.y * ((_189.u_Face.y < 0.0) ? fast::max((_189.u_Iris[_4883].x - _2692) - (_2488 - _2698), 0.0) : fast::max((_2488 + _2698) - (_189.u_Iris[_4883].x + _2692), 0.0));
                        float _2730 = (_189.u_Face.z * 0.07999999821186065673828125) * _189.u_Iris[_4883].w;
                        float2 _2758 = _189.u_Iris[_4883].zw * 0.5;
                        float2 _2759 = abs((_5090.xy - float2(_2724, _2730)) - _189.u_Iris[_4883].xy) / _2758;
                        float2 _2762 = _2759 * _2759;
                        float _2767 = 1.0 - smoothstep(0.75, 1.25, dot(_2762, _2762));
                        float2 _2779 = abs(_5090.xy - _189.u_Iris[_4883].xy) / _2758;
                        float2 _2782 = _2779 * _2779;
                        float _2105 = _189.u_Iris[_4883].x - (0.5 * _189.u_Iris[_4883].z);
                        _5128 = float2(_2105 - (0.64999997615814208984375 * abs(_5090.x - _2105)), _5090.y);
                        _5119 = float4(_2724, _2730, _2767, fast::max((1.0 - smoothstep(0.75, 1.25, dot(_2782, _2782))) - _2767, 0.0));
                    }
                    else
                    {
                        _5128 = _4928;
                        _5119 = _4914;
                    }
                    bool _2124 = _5090.z > 0.0;
                    float _5145;
                    float _5153;
                    float _5160;
                    if (_2124)
                    {
                        float _5101;
                        if (_2049)
                        {
                            _5101 = _189.u_Tilt.x;
                        }
                        else
                        {
                            _5101 = _189.u_Tilt.y;
                        }
                        _5160 = _5090.z / ((0.039999999105930328369140625 * _189.u_Eyes[_4883].z) * fast::max(_1875, 0.001000000047497451305389404296875));
                        _5153 = ((_189.u_Glint.z > 0.0) ? _189.u_Glint.z : 1.35000002384185791015625) * _189.u_Eyes[_4883].w;
                        _5145 = _5101;
                    }
                    else
                    {
                        _5160 = _4994;
                        _5153 = _4975;
                        _5145 = _4958;
                    }
                    _5159 = _5160;
                    _5152 = _5153;
                    _5144 = _5145;
                    _5135 = _2124 ? _5090.z : _4943;
                    _5126 = _5128;
                    _5117 = _5119;
                    _5113 = _4892 * _5090.w;
                    _5108 = _5090.xy;
                }
                bool _2169 = _189.u_Mouth.z > 0.0;
                bool _2175;
                if (_2169)
                {
                    _2175 = _189.u_Glint.w > 0.5;
                }
                else
                {
                    _2175 = _2169;
                }
                float2 _4907;
                float _4939;
                float _4954;
                float _4971;
                float _5016;
                if (_2175)
                {
                    float3 _4901;
                    do
                    {
                        float _2813 = _4885.x - _189.u_Mouth.x;
                        float _2817 = _2813 / (0.5 * _189.u_Mouth.z);
                        float _2830 = (_189.u_Tilt.z * _2813) + ((_189.u_Tilt.w * _2817) * _2817);
                        float _2837 = (_4885.y - _2830) - _189.u_Mouth.y;
                        float _2839 = 1.7000000476837158203125 * _189.u_Mouth.w;
                        float _2846 = fast::max((2.2999999523162841796875 * _189.u_Mouth.w) - _2830, 0.800000011920928955078125 * _189.u_Mouth.w);
                        bool _2849 = abs(_2817) >= 2.0;
                        bool _2857;
                        if (!_2849)
                        {
                            _2857 = _2837 < (_189.u_Mouth.w * (-1.7000000476837158203125));
                        }
                        else
                        {
                            _2857 = _2849;
                        }
                        if (_2857 || (_2837 > _2846))
                        {
                            _4901 = float3(_4885, 1.0);
                            break;
                        }
                        float _2872 = fast::max(0.0, 1.0 - (_2817 * _2817));
                        float _2888 = (((1.14999997615814208984375 * _189.u_Face.w) * _189.u_Mouth.w) * _2872) * sqrt(_2872);
                        float _2895 = ((0.800000011920928955078125 * _189.u_Face.w) * _189.u_Mouth.w) * (0.5 * (1.0 + cos(_2817 * 1.57079637050628662109375)));
                        float _2898 = _2888 - _2895;
                        float _2902 = -_2895;
                        float _4896;
                        if (_2837 < _2902)
                        {
                            _4896 = (_189.u_Mouth.w * (-1.7000000476837158203125)) + (((_2837 + _2839) * _2839) / fast::max(_2839 - _2895, 9.9999999747524270787835121154785e-07));
                        }
                        else
                        {
                            float _4897;
                            if (_2837 < _2898)
                            {
                                _4897 = _2898 - _2837;
                            }
                            else
                            {
                                float _2939 = 1.0 - fast::clamp((_2837 - _2898) / fast::max(_2846 - _2898, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                                _4897 = _2837 - ((_2898 * _2939) * _2939);
                            }
                            _4896 = _4897;
                        }
                        float _4898;
                        if (_2837 >= _2902)
                        {
                            _4898 = 1.0 - ((0.699999988079071044921875 * fast::min(1.0, _2888 / (0.5 * _189.u_Mouth.w))) * (1.0 - smoothstep(0.100000001490116119384765625, 1.0, (_2837 + _2895) / fast::max(_2888 + (0.119999997317790985107421875 * _189.u_Mouth.w), 9.9999999747524270787835121154785e-07))));
                        }
                        else
                        {
                            _4898 = 1.0;
                        }
                        _4901 = float3(_4885.x, (_4885.y + _4896) - _2837, _4898);
                        break;
                    } while(false);
                    _5016 = _4892 * _4901.z;
                    _4971 = _4975;
                    _4954 = _4958;
                    _4939 = _4943;
                    _4907 = _4901.xy;
                }
                else
                {
                    float2 _4908;
                    float _4947;
                    float _4962;
                    float _4979;
                    float _5017;
                    if (_2169)
                    {
                        float3 _4888;
                        do
                        {
                            float _3011 = 1.60000002384185791015625 * _189.u_Mouth.w;
                            float _3013 = 5.0 * _189.u_Mouth.w;
                            float _3018 = _4885.x - _189.u_Mouth.x;
                            float _3020 = _3018 / (_189.u_Mouth.z * 0.5);
                            float _3039 = ((_4885.y - (_189.u_Tilt.z * _3018)) - ((_189.u_Tilt.w * _3020) * _3020)) - _189.u_Mouth.y;
                            bool _3042 = abs(_3020) >= 1.5;
                            bool _3050;
                            if (!_3042)
                            {
                                _3050 = _3039 < (_189.u_Mouth.w * (-1.60000002384185791015625));
                            }
                            else
                            {
                                _3050 = _3042;
                            }
                            if (_3050 || (_3039 > _3013))
                            {
                                _4888 = float3(_4885, 0.0);
                                break;
                            }
                            float _3065 = fast::max(0.0, 1.0 - (_3020 * _3020));
                            float _3077 = (_189.u_Face.w * _189.u_Mouth.w) * _3065;
                            float _3079 = 0.14000000059604644775390625 * _3077;
                            float _3082 = _3077 * (-0.14000000059604644775390625);
                            if ((_3039 >= _3082) && (_3039 < _3077))
                            {
                                _4888 = float3(_189.u_Mouth.xy, fast::clamp((_3039 + _3079) / fast::max(_3077 + _3079, 9.9999999747524270787835121154785e-07), 0.001000000047497451305389404296875, 1.0));
                                break;
                            }
                            bool _3105 = _3039 < 0.0;
                            float _4886;
                            if (_3105)
                            {
                                _4886 = _3082 - _3039;
                            }
                            else
                            {
                                _4886 = _3039 - _3077;
                            }
                            float _4887;
                            if (_3105)
                            {
                                _4887 = (_189.u_Mouth.w * (-1.60000002384185791015625)) + (((_3039 + _3011) * _3011) / fast::max(_3011 - _3079, 9.9999999747524270787835121154785e-07));
                            }
                            else
                            {
                                float _3155 = fast::clamp((_3039 - _3077) / fast::max(_3013 - _3077, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                                float _3168 = 1.0 - _3155;
                                _4887 = fast::max(_3039 - ((((mix(_3065, (1.0 + cos(_3020 * 2.094395160675048828125)) * 0.425000011920928955078125, smoothstep(0.0, 0.3499999940395355224609375, _3155)) * _189.u_Face.w) * _189.u_Mouth.w) * _3168) * _3168), 0.0);
                            }
                            _4888 = float3(_4885.x, (_4885.y + _4887) - _3039, -((0.5 * fast::min(1.0, (5.0 * _3077) / _189.u_Mouth.w)) * (1.0 - smoothstep(0.0, 0.319999992847442626953125 * _189.u_Mouth.w, _4886))));
                            break;
                        } while(false);
                        bool _2208 = _4888.z > 0.0;
                        float _4948;
                        float _5018;
                        if (_2208)
                        {
                            _5018 = _4892 * (mix(0.62000000476837158203125, 0.4000000059604644775390625, smoothstep(0.0, 0.300000011920928955078125, _4888.z)) + (0.1500000059604644775390625 * smoothstep(0.60000002384185791015625, 1.0, _4888.z)));
                            _4948 = 0.070000000298023223876953125 * _189.u_Mouth.z;
                        }
                        else
                        {
                            _5018 = _4892 * (1.0 + _4888.z);
                            _4948 = _4943;
                        }
                        _5017 = _5018;
                        _4979 = _2208 ? 0.0 : _4975;
                        _4962 = _2208 ? _189.u_Tilt.z : _4958;
                        _4947 = _4948;
                        _4908 = _4888.xy;
                    }
                    else
                    {
                        _5017 = _4892;
                        _4979 = _4975;
                        _4962 = _4958;
                        _4947 = _4943;
                        _4908 = _4885;
                    }
                    _5016 = _5017;
                    _4971 = _4979;
                    _4954 = _4962;
                    _4939 = _4947;
                    _4907 = _4908;
                }
                float4 _3211 = _189.u_MvpF * float4((_4907.x - 0.5) * _189.sizeF.x, 0.0, (_4907.y - 0.5) * _189.sizeF.y, 1.0);
                float3x3 _3220 = float3x3(_189.ndcToUv[0].xyz, _189.ndcToUv[1].xyz, _189.ndcToUv[2].xyz);
                float2 _3238 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3211.xy / float2(_3211.w), 1.0)).xy));
                float4 _3247 = u_CamY.sample(u_CamYSmplr, _3238);
                float _3248 = _3247.x;
                float4 _3251 = u_CamC.sample(u_CamCSmplr, _3238);
                float2 _3254 = _3251.xy - float2(0.5);
                float _3257 = _3254.y;
                float _3262 = _3254.x;
                float3 _3277 = fast::clamp(float3(_3248 + (1.401999950408935546875 * _3257), (_3248 - (0.3441359996795654296875 * _3262)) - (0.71413600444793701171875 * _3257), _3248 + (1.77199995517730712890625 * _3262)), float3(0.0), float3(1.0));
                float3 _4968;
                if ((_4914.z + _4914.w) > 0.0)
                {
                    float2 _2255 = _4907 - _4914.xy;
                    float4 _3298 = _189.u_MvpF * float4((_2255.x - 0.5) * _189.sizeF.x, 0.0, (_2255.y - 0.5) * _189.sizeF.y, 1.0);
                    float2 _3325 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3298.xy / float2(_3298.w), 1.0)).xy));
                    float4 _3334 = u_CamY.sample(u_CamYSmplr, _3325);
                    float _3335 = _3334.x;
                    float2 _3341 = u_CamC.sample(u_CamCSmplr, _3325).xy - float2(0.5);
                    float _3344 = _3341.y;
                    float _3349 = _3341.x;
                    float4 _3385 = _189.u_MvpF * float4((_4928.x - 0.5) * _189.sizeF.x, 0.0, (_4928.y - 0.5) * _189.sizeF.y, 1.0);
                    float2 _3412 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3385.xy / float2(_3385.w), 1.0)).xy));
                    float4 _3421 = u_CamY.sample(u_CamYSmplr, _3412);
                    float _3422 = _3421.x;
                    float2 _3428 = u_CamC.sample(u_CamCSmplr, _3412).xy - float2(0.5);
                    float _3431 = _3428.y;
                    float _3436 = _3428.x;
                    _4968 = ((_3277 * ((1.0 - _4914.z) - _4914.w)) + (fast::clamp(float3(_3335 + (1.401999950408935546875 * _3344), (_3335 - (0.3441359996795654296875 * _3349)) - (0.71413600444793701171875 * _3344), _3335 + (1.77199995517730712890625 * _3349)), float3(0.0), float3(1.0)) * _4914.z)) + (fast::clamp(float3(_3422 + (1.401999950408935546875 * _3431), (_3422 - (0.3441359996795654296875 * _3436)) - (0.71413600444793701171875 * _3431), _3422 + (1.77199995517730712890625 * _3436)), float3(0.0), float3(1.0)) * _4914.w);
                }
                else
                {
                    _4968 = _3277;
                }
                float3 _5008;
                if (_4939 > 0.0)
                {
                    float2 _2275 = float2(_4939, _4939 * _4954);
                    float2 _2279 = _2275 * 2.0;
                    float2 _2280 = _4907 - _2279;
                    float4 _3472 = _189.u_MvpF * float4((_2280.x - 0.5) * _189.sizeF.x, 0.0, (_2280.y - 0.5) * _189.sizeF.y, 1.0);
                    float2 _3499 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3472.xy / float2(_3472.w), 1.0)).xy));
                    float4 _3508 = u_CamY.sample(u_CamYSmplr, _3499);
                    float _3509 = _3508.x;
                    float2 _3515 = u_CamC.sample(u_CamCSmplr, _3499).xy - float2(0.5);
                    float _3518 = _3515.y;
                    float _3523 = _3515.x;
                    float2 _2285 = _4907 - _2275;
                    float4 _3559 = _189.u_MvpF * float4((_2285.x - 0.5) * _189.sizeF.x, 0.0, (_2285.y - 0.5) * _189.sizeF.y, 1.0);
                    float2 _3586 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3559.xy / float2(_3559.w), 1.0)).xy));
                    float4 _3595 = u_CamY.sample(u_CamYSmplr, _3586);
                    float _3596 = _3595.x;
                    float2 _3602 = u_CamC.sample(u_CamCSmplr, _3586).xy - float2(0.5);
                    float _3605 = _3602.y;
                    float _3610 = _3602.x;
                    float2 _2290 = _4907 + _2275;
                    float4 _3646 = _189.u_MvpF * float4((_2290.x - 0.5) * _189.sizeF.x, 0.0, (_2290.y - 0.5) * _189.sizeF.y, 1.0);
                    float2 _3673 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3646.xy / float2(_3646.w), 1.0)).xy));
                    float4 _3682 = u_CamY.sample(u_CamYSmplr, _3673);
                    float _3683 = _3682.x;
                    float2 _3689 = u_CamC.sample(u_CamCSmplr, _3673).xy - float2(0.5);
                    float _3692 = _3689.y;
                    float _3697 = _3689.x;
                    float2 _2296 = _4907 + _2279;
                    float4 _3733 = _189.u_MvpF * float4((_2296.x - 0.5) * _189.sizeF.x, 0.0, (_2296.y - 0.5) * _189.sizeF.y, 1.0);
                    float2 _3760 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3733.xy / float2(_3733.w), 1.0)).xy));
                    float4 _3769 = u_CamY.sample(u_CamYSmplr, _3760);
                    float _3770 = _3769.x;
                    float4 _3773 = u_CamC.sample(u_CamCSmplr, _3760);
                    float2 _3776 = _3773.xy - float2(0.5);
                    float _3779 = _3776.y;
                    float _3784 = _3776.x;
                    float3 _2299 = ((((_4968 + fast::clamp(float3(_3509 + (1.401999950408935546875 * _3518), (_3509 - (0.3441359996795654296875 * _3523)) - (0.71413600444793701171875 * _3518), _3509 + (1.77199995517730712890625 * _3523)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3596 + (1.401999950408935546875 * _3605), (_3596 - (0.3441359996795654296875 * _3610)) - (0.71413600444793701171875 * _3605), _3596 + (1.77199995517730712890625 * _3610)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3683 + (1.401999950408935546875 * _3692), (_3683 - (0.3441359996795654296875 * _3697)) - (0.71413600444793701171875 * _3692), _3683 + (1.77199995517730712890625 * _3697)), float3(0.0), float3(1.0))) + fast::clamp(float3(_3770 + (1.401999950408935546875 * _3779), (_3770 - (0.3441359996795654296875 * _3784)) - (0.71413600444793701171875 * _3779), _3770 + (1.77199995517730712890625 * _3784)), float3(0.0), float3(1.0))) * 0.20000000298023223876953125;
                    bool _2301 = _4971 > 0.0;
                    bool _2307;
                    if (_2301)
                    {
                        _2307 = _189.u_Glint.z > 0.0;
                    }
                    else
                    {
                        _2307 = _2301;
                    }
                    float3 _5009;
                    if (_2307)
                    {
                        float2 _2313 = _1639 + float2(0.0, _4971);
                        float4 _3820 = _189.u_MvpF * float4((_2313.x - 0.5) * _189.sizeF.x, 0.0, (_2313.y - 0.5) * _189.sizeF.y, 1.0);
                        float2 _3847 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3820.xy / float2(_3820.w), 1.0)).xy));
                        float4 _3856 = u_CamY.sample(u_CamYSmplr, _3847);
                        float _3857 = _3856.x;
                        float2 _3863 = u_CamC.sample(u_CamCSmplr, _3847).xy - float2(0.5);
                        float _3866 = _3863.y;
                        float _3871 = _3863.x;
                        _5009 = mix(_2299, fast::clamp(float3(_3857 + (1.401999950408935546875 * _3866), (_3857 - (0.3441359996795654296875 * _3871)) - (0.71413600444793701171875 * _3866), _3857 + (1.77199995517730712890625 * _3871)), float3(0.0), float3(1.0)) * 0.7799999713897705078125, float3(_4994));
                    }
                    else
                    {
                        float3 _5010;
                        if (_2301)
                        {
                            float2 _2326 = _1639 + float2(0.0, _4971);
                            float2 _2329 = float2(0.300000011920928955078125 * _4939, 0.0);
                            float4 _3907 = _189.u_MvpF * float4((_2326.x - 0.5) * _189.sizeF.x, 0.0, (_2326.y - 0.5) * _189.sizeF.y, 1.0);
                            float2 _3934 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3907.xy / float2(_3907.w), 1.0)).xy));
                            float4 _3943 = u_CamY.sample(u_CamYSmplr, _3934);
                            float _3944 = _3943.x;
                            float2 _3950 = u_CamC.sample(u_CamCSmplr, _3934).xy - float2(0.5);
                            float _3953 = _3950.y;
                            float _3958 = _3950.x;
                            float2 _2334 = _2326 - _2329;
                            float4 _3994 = _189.u_MvpF * float4((_2334.x - 0.5) * _189.sizeF.x, 0.0, (_2334.y - 0.5) * _189.sizeF.y, 1.0);
                            float2 _4021 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_3994.xy / float2(_3994.w), 1.0)).xy));
                            float4 _4030 = u_CamY.sample(u_CamYSmplr, _4021);
                            float _4031 = _4030.x;
                            float2 _4037 = u_CamC.sample(u_CamCSmplr, _4021).xy - float2(0.5);
                            float _4040 = _4037.y;
                            float _4045 = _4037.x;
                            float2 _2338 = _2326 + _2329;
                            float4 _4081 = _189.u_MvpF * float4((_2338.x - 0.5) * _189.sizeF.x, 0.0, (_2338.y - 0.5) * _189.sizeF.y, 1.0);
                            float2 _4108 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_4081.xy / float2(_4081.w), 1.0)).xy));
                            float4 _4117 = u_CamY.sample(u_CamYSmplr, _4108);
                            float _4118 = _4117.x;
                            float2 _4124 = u_CamC.sample(u_CamCSmplr, _4108).xy - float2(0.5);
                            float _4127 = _4124.y;
                            float _4132 = _4124.x;
                            float2 _2343 = _2329.yx;
                            float2 _2344 = _2326 - _2343;
                            float4 _4168 = _189.u_MvpF * float4((_2344.x - 0.5) * _189.sizeF.x, 0.0, (_2344.y - 0.5) * _189.sizeF.y, 1.0);
                            float2 _4195 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_4168.xy / float2(_4168.w), 1.0)).xy));
                            float4 _4204 = u_CamY.sample(u_CamYSmplr, _4195);
                            float _4205 = _4204.x;
                            float2 _4211 = u_CamC.sample(u_CamCSmplr, _4195).xy - float2(0.5);
                            float _4214 = _4211.y;
                            float _4219 = _4211.x;
                            float2 _2350 = _2326 + _2343;
                            float4 _4255 = _189.u_MvpF * float4((_2350.x - 0.5) * _189.sizeF.x, 0.0, (_2350.y - 0.5) * _189.sizeF.y, 1.0);
                            float2 _4282 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_4255.xy / float2(_4255.w), 1.0)).xy));
                            float4 _4291 = u_CamY.sample(u_CamYSmplr, _4282);
                            float _4292 = _4291.x;
                            float2 _4298 = u_CamC.sample(u_CamCSmplr, _4282).xy - float2(0.5);
                            float _4301 = _4298.y;
                            float _4306 = _4298.x;
                            float3 _2356 = _2299 + (fast::clamp(float3(_3944 + (1.401999950408935546875 * _3953), (_3944 - (0.3441359996795654296875 * _3958)) - (0.71413600444793701171875 * _3953), _3944 + (1.77199995517730712890625 * _3958)), float3(0.0), float3(1.0)) - ((((fast::clamp(float3(_4031 + (1.401999950408935546875 * _4040), (_4031 - (0.3441359996795654296875 * _4045)) - (0.71413600444793701171875 * _4040), _4031 + (1.77199995517730712890625 * _4045)), float3(0.0), float3(1.0)) + fast::clamp(float3(_4118 + (1.401999950408935546875 * _4127), (_4118 - (0.3441359996795654296875 * _4132)) - (0.71413600444793701171875 * _4127), _4118 + (1.77199995517730712890625 * _4132)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4205 + (1.401999950408935546875 * _4214), (_4205 - (0.3441359996795654296875 * _4219)) - (0.71413600444793701171875 * _4214), _4205 + (1.77199995517730712890625 * _4219)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4292 + (1.401999950408935546875 * _4301), (_4292 - (0.3441359996795654296875 * _4306)) - (0.71413600444793701171875 * _4301), _4292 + (1.77199995517730712890625 * _4306)), float3(0.0), float3(1.0))) * 0.25));
                            _5010 = fast::max(_2356, float3(0.0));
                        }
                        else
                        {
                            _5010 = _2299;
                        }
                        _5009 = _5010;
                    }
                    _5008 = _5009;
                }
                else
                {
                    _5008 = _4968;
                }
                float3 _5011;
                if (_189.u_Glint.x > 0.0)
                {
                    float _2383 = length((_1639 - _189.u_Mouth.xy) * float2(1.0, _189.sizeF.y / _189.sizeF.x)) / fast::max(_189.u_Mouth.z, 9.9999997473787516355514526367188e-05);
                    float _2391 = 0.5 + (0.5 * cos((2.2000000476837158203125 * _2383) - _189.u_Glint.y));
                    float _2403 = _2391 * (((_2391 * _2391) * smoothstep(0.5, 0.89999997615814208984375, _2383)) * (1.0 - smoothstep(1.60000002384185791015625, 3.599999904632568359375, _2383)));
                    float3 _5012;
                    if (_2403 > 0.00999999977648258209228515625)
                    {
                        float2 _2410 = float2(0.119999997317790985107421875 * _189.u_Mouth.z, 0.0);
                        float2 _2413 = _4907 - _2410;
                        float4 _4342 = _189.u_MvpF * float4((_2413.x - 0.5) * _189.sizeF.x, 0.0, (_2413.y - 0.5) * _189.sizeF.y, 1.0);
                        float2 _4369 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_4342.xy / float2(_4342.w), 1.0)).xy));
                        float4 _4378 = u_CamY.sample(u_CamYSmplr, _4369);
                        float _4379 = _4378.x;
                        float2 _4385 = u_CamC.sample(u_CamCSmplr, _4369).xy - float2(0.5);
                        float _4388 = _4385.y;
                        float _4393 = _4385.x;
                        float2 _2417 = _4907 + _2410;
                        float4 _4429 = _189.u_MvpF * float4((_2417.x - 0.5) * _189.sizeF.x, 0.0, (_2417.y - 0.5) * _189.sizeF.y, 1.0);
                        float2 _4456 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_4429.xy / float2(_4429.w), 1.0)).xy));
                        float4 _4465 = u_CamY.sample(u_CamYSmplr, _4456);
                        float _4466 = _4465.x;
                        float2 _4472 = u_CamC.sample(u_CamCSmplr, _4456).xy - float2(0.5);
                        float _4475 = _4472.y;
                        float _4480 = _4472.x;
                        float2 _2422 = _2410.yx;
                        float2 _2423 = _4907 - _2422;
                        float4 _4516 = _189.u_MvpF * float4((_2423.x - 0.5) * _189.sizeF.x, 0.0, (_2423.y - 0.5) * _189.sizeF.y, 1.0);
                        float2 _4543 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_4516.xy / float2(_4516.w), 1.0)).xy));
                        float4 _4552 = u_CamY.sample(u_CamYSmplr, _4543);
                        float _4553 = _4552.x;
                        float2 _4559 = u_CamC.sample(u_CamCSmplr, _4543).xy - float2(0.5);
                        float _4562 = _4559.y;
                        float _4567 = _4559.x;
                        float2 _2429 = _4907 + _2422;
                        float4 _4603 = _189.u_MvpF * float4((_2429.x - 0.5) * _189.sizeF.x, 0.0, (_2429.y - 0.5) * _189.sizeF.y, 1.0);
                        float2 _4630 = float2(1.0) - abs(float2(1.0) - abs((_3220 * float3(_4603.xy / float2(_4603.w), 1.0)).xy));
                        float4 _4639 = u_CamY.sample(u_CamYSmplr, _4630);
                        float _4640 = _4639.x;
                        float2 _4646 = u_CamC.sample(u_CamCSmplr, _4630).xy - float2(0.5);
                        float _4649 = _4646.y;
                        float _4654 = _4646.x;
                        float3 _2445 = _5008 * (1.0 + ((_189.u_Glint.x * _2403) * smoothstep(0.0199999995529651641845703125, 0.20000000298023223876953125, dot(_5008 - ((((fast::clamp(float3(_4379 + (1.401999950408935546875 * _4388), (_4379 - (0.3441359996795654296875 * _4393)) - (0.71413600444793701171875 * _4388), _4379 + (1.77199995517730712890625 * _4393)), float3(0.0), float3(1.0)) + fast::clamp(float3(_4466 + (1.401999950408935546875 * _4475), (_4466 - (0.3441359996795654296875 * _4480)) - (0.71413600444793701171875 * _4475), _4466 + (1.77199995517730712890625 * _4480)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4553 + (1.401999950408935546875 * _4562), (_4553 - (0.3441359996795654296875 * _4567)) - (0.71413600444793701171875 * _4562), _4553 + (1.77199995517730712890625 * _4567)), float3(0.0), float3(1.0))) + fast::clamp(float3(_4640 + (1.401999950408935546875 * _4649), (_4640 - (0.3441359996795654296875 * _4654)) - (0.71413600444793701171875 * _4649), _4640 + (1.77199995517730712890625 * _4654)), float3(0.0), float3(1.0))) * 0.25), float3(0.33329999446868896484375)))));
                        _5012 = _2445;
                    }
                    else
                    {
                        _5012 = _5008;
                    }
                    _5011 = _5012;
                }
                else
                {
                    _5011 = _5008;
                }
                _1643 = _4881 + (_5011 * _5016);
                _1649 = float2(-_4882.y, _4882.x);
            }
            out.o_Color = float4(((_4881 / float3(float(_1608))) * in.v_Shade) * _1597, _1597);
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
