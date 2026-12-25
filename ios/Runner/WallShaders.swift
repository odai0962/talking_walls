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
        float2 v_Fill [[user(locn1)]];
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
        float3 _144;
        if (_25.u_Move.z > 0.5)
        {
            float3 _143 = _40;
            _143.y = ((in.a_Shape.x * _25.size.z) * _25.u_Move.x) * (1.0 + (_25.u_Move.y * (1.0 - in.a_Shape.y)));
            out.v_Fill = float2(0.0);
            out.v_Shade = 1.0 + ((in.a_Shape.w * _25.u_Move.w) * _25.u_Move.x);
            _144 = mix(_143, (float3x3(_25.headRot[0].xyz, _25.headRot[1].xyz, _25.headRot[2].xyz) * (_143 - _25.neck.xyz)) + _25.neck.xyz, float3(in.a_Shape.y));
        }
        else
        {
            out.v_Fill = in.a_Fill;
            out.v_Shade = 1.0 - ((in.a_Shape.z * 0.4199999868869781494140625) * _25.u_Move.x);
            _144 = _40;
        }
        out.gl_Position = _25.u_Mvp * float4(_144, 1.0);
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
        float4 tilt;
        float4 u_Face;
    };

    struct figure_fragment_main_out
    {
        float4 o_Color [[color(0)]];
    };

    struct figure_fragment_main_in
    {
        float2 v_Uv [[user(locn0)]];
        float2 v_Fill [[user(locn1)]];
        float v_Shade [[user(locn2)]];
    };

    fragment figure_fragment_main_out figure_fragment_main(figure_fragment_main_in in [[stage_in]], constant FigureF& _161 [[buffer(0)]], texture2d<float> u_CamY [[texture(0)]], texture2d<float> u_CamC [[texture(1)]], texture2d<float> u_Mask [[texture(2)]], sampler u_CamYSmplr [[sampler(0)]], sampler u_CamCSmplr [[sampler(1)]], sampler u_MaskSmplr [[sampler(2)]])
    {
        figure_fragment_main_out out = {};
        do
        {
            if (_161.u_MoveF.z < 0.5)
            {
                float2 _598 = in.v_Uv + in.v_Fill;
                float4 _891 = _161.u_MvpF * float4((_598.x - 0.5) * _161.sizeF.x, 0.0, (_598.y - 0.5) * _161.sizeF.y, 1.0);
                float2 _918 = float2(1.0) - abs(float2(1.0) - abs((float3x3(_161.ndcToUv[0].xyz, _161.ndcToUv[1].xyz, _161.ndcToUv[2].xyz) * float3(_891.xy / float2(_891.w), 1.0)).xy));
                float4 _927 = u_CamY.sample(u_CamYSmplr, _918);
                float _928 = _927.x;
                float2 _934 = u_CamC.sample(u_CamCSmplr, _918).xy - float2(0.5);
                float _937 = _934.y;
                float _942 = _934.x;
                out.o_Color = float4(fast::clamp(float3(_928 + (1.401999950408935546875 * _937), (_928 - (0.3441359996795654296875 * _942)) - (0.71413600444793701171875 * _937), _928 + (1.77199995517730712890625 * _942)), float3(0.0), float3(1.0)) * in.v_Shade, 1.0);
                break;
            }
            float4 _614 = u_Mask.sample(u_MaskSmplr, in.v_Uv);
            float _621 = mix(1.0, _614.x, smoothstep(0.0, 0.119999997317790985107421875, _161.u_MoveF.x));
            if (_621 < 0.0040000001899898052215576171875)
            {
                discard_fragment();
            }
            float2 _2353;
            float _2359;
            float _2365;
            float _2372;
            float _2379;
            _2379 = 0.0;
            _2372 = 0.0;
            _2365 = 0.0;
            _2359 = in.v_Shade;
            _2353 = in.v_Uv;
            float2 _2405;
            float _2408;
            float _2411;
            float _2417;
            float _2422;
            for (int _2352 = 0; _2352 < 2; _2379 = _2422, _2372 = _2417, _2365 = _2411, _2359 = _2408, _2353 = _2405, _2352++)
            {
                if (_161.u_Eyes[_2352].z <= 0.0)
                {
                    _2422 = _2379;
                    _2417 = _2372;
                    _2411 = _2365;
                    _2408 = _2359;
                    _2405 = _2353;
                    continue;
                }
                bool _655 = _2352 == 0;
                float _2392;
                if (_655)
                {
                    _2392 = _161.tilt.x;
                }
                else
                {
                    _2392 = _161.tilt.y;
                }
                float4 _2394;
                do
                {
                    float4 _985 = float4(_2353, 0.0, 1.0);
                    float _988 = _161.u_Eyes[_2352].z * 0.5;
                    float _991 = _161.u_Eyes[_2352].w * 0.5;
                    float _996 = _2353.x - _161.u_Eyes[_2352].x;
                    float _998 = _996 / _988;
                    if (abs(_998) >= 1.0)
                    {
                        _2394 = _985;
                        break;
                    }
                    float _1017 = (_2353.y - (_2392 * _996)) - _161.u_Eyes[_2352].y;
                    float _1021 = 1.0 - (_998 * _998);
                    float _1022 = sqrt(_1021);
                    float _1026 = (_161.u_Eyes[_2352].w * (-0.425000011920928955078125)) * _1022;
                    float _1032 = _1026 - ((_161.u_Eyes[_2352].w * 0.625) * _1022);
                    float _1035 = _991 * _1022;
                    float _1040 = mix(_1026, _1035, _161.u_Face.x);
                    if ((_1017 <= _1032) || (_1017 >= _1035))
                    {
                        _2394 = _985;
                        break;
                    }
                    if (_1017 < _1040)
                    {
                        float _1058 = (_161.u_Eyes[_2352].w * 0.20999999344348907470703125) * _1022;
                        float _1061 = _1040 - _1017;
                        float _1072 = fast::clamp((_1017 - _1032) / fast::max((_1040 - _1058) - _1032, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                        float _2393;
                        if (_1061 < _1058)
                        {
                            _2393 = _1026 - _1061;
                        }
                        else
                        {
                            _2393 = mix(_1032, _1026 - _1058, _1072);
                        }
                        float _1100 = (_161.u_Face.x * smoothstep(0.0, 0.25, _1072)) * smoothstep(_1058 * 0.60000002384185791015625, _1058 * 1.39999997615814208984375, _1061);
                        _2394 = float4(_2353.x, (_2353.y + _2393) - _1017, (0.039999999105930328369140625 * _161.u_Eyes[_2352].z) * _1100, 1.0 + (((0.1599999964237213134765625 * _1100) * _1022) * sin(3.1415927410125732421875 * _1072)));
                        break;
                    }
                    float _1127 = _1017 / _991;
                    float _1136 = fast::clamp(_1021 - (_1127 * _1127), 0.0, 1.0);
                    _2394 = float4(_2353 - (float2((_161.u_Face.y * 0.17000000178813934326171875) * _988, (_161.u_Face.z * 0.119999997317790985107421875) * _991) * (_1136 * (2.0 - _1136))), 0.0, 1.0 - ((0.300000011920928955078125 * _161.u_Face.x) * (1.0 - smoothstep(0.0, _161.u_Eyes[_2352].w * 0.17499999701976776123046875, _1017 - _1040))));
                    break;
                } while(false);
                bool _682 = _2394.z > 0.0;
                float _2418;
                float _2423;
                if (_682)
                {
                    float _2401;
                    if (_655)
                    {
                        _2401 = _161.tilt.x;
                    }
                    else
                    {
                        _2401 = _161.tilt.y;
                    }
                    _2423 = 1.35000002384185791015625 * _161.u_Eyes[_2352].w;
                    _2418 = _2401;
                }
                else
                {
                    _2423 = _2379;
                    _2418 = _2372;
                }
                _2422 = _2423;
                _2417 = _2418;
                _2411 = _682 ? _2394.z : _2365;
                _2408 = _2359 * _2394.w;
                _2405 = _2394.xy;
            }
            float2 _2362;
            float _2364;
            float _2371;
            float _2378;
            float _2388;
            if (_161.u_Mouth.z > 0.0)
            {
                float3 _2356;
                do
                {
                    float _1201 = 1.60000002384185791015625 * _161.u_Mouth.w;
                    float _1203 = 5.0 * _161.u_Mouth.w;
                    float _1208 = _2353.x - _161.u_Mouth.x;
                    float _1210 = _1208 / (_161.u_Mouth.z * 0.5);
                    float _1223 = (_2353.y - (_161.tilt.z * _1208)) - _161.u_Mouth.y;
                    bool _1226 = abs(_1210) >= 1.5;
                    bool _1234;
                    if (!_1226)
                    {
                        _1234 = _1223 < (_161.u_Mouth.w * (-1.60000002384185791015625));
                    }
                    else
                    {
                        _1234 = _1226;
                    }
                    if (_1234 || (_1223 > _1203))
                    {
                        _2356 = float3(_2353, 0.0);
                        break;
                    }
                    float _1249 = fast::max(0.0, 1.0 - (_1210 * _1210));
                    float _1261 = (_161.u_Face.w * _161.u_Mouth.w) * _1249;
                    float _1263 = 0.14000000059604644775390625 * _1261;
                    float _1266 = _1261 * (-0.14000000059604644775390625);
                    if ((_1223 >= _1266) && (_1223 < _1261))
                    {
                        _2356 = float3(_161.u_Mouth.xy, fast::clamp((_1223 + _1263) / fast::max(_1261 + _1263, 9.9999999747524270787835121154785e-07), 0.001000000047497451305389404296875, 1.0));
                        break;
                    }
                    bool _1289 = _1223 < 0.0;
                    float _2354;
                    if (_1289)
                    {
                        _2354 = _1266 - _1223;
                    }
                    else
                    {
                        _2354 = _1223 - _1261;
                    }
                    float _2355;
                    if (_1289)
                    {
                        _2355 = (_161.u_Mouth.w * (-1.60000002384185791015625)) + (((_1223 + _1201) * _1201) / fast::max(_1201 - _1263, 9.9999999747524270787835121154785e-07));
                    }
                    else
                    {
                        float _1339 = fast::clamp((_1223 - _1261) / fast::max(_1203 - _1261, 9.9999999747524270787835121154785e-07), 0.0, 1.0);
                        float _1352 = 1.0 - _1339;
                        _2355 = fast::max(_1223 - ((((mix(_1249, (1.0 + cos(_1210 * 2.094395160675048828125)) * 0.425000011920928955078125, smoothstep(0.0, 0.3499999940395355224609375, _1339)) * _161.u_Face.w) * _161.u_Mouth.w) * _1352) * _1352), 0.0);
                    }
                    _2356 = float3(_2353.x, (_2353.y + _2355) - _1223, -((0.5 * fast::min(1.0, (5.0 * _1261) / _161.u_Mouth.w)) * (1.0 - smoothstep(0.0, 0.319999992847442626953125 * _161.u_Mouth.w, _2354))));
                    break;
                } while(false);
                bool _726 = _2356.z > 0.0;
                float _2366;
                float _2389;
                if (_726)
                {
                    _2389 = _2359 * (mix(0.62000000476837158203125, 0.4000000059604644775390625, smoothstep(0.0, 0.300000011920928955078125, _2356.z)) + (0.300000011920928955078125 * smoothstep(0.60000002384185791015625, 1.0, _2356.z)));
                    _2366 = 0.070000000298023223876953125 * _161.u_Mouth.z;
                }
                else
                {
                    _2389 = _2359 * (1.0 + _2356.z);
                    _2366 = _2365;
                }
                _2388 = _2389;
                _2378 = _726 ? 0.0 : _2379;
                _2371 = _726 ? _161.tilt.z : _2372;
                _2364 = _2366;
                _2362 = _2356.xy;
            }
            else
            {
                _2388 = _2359;
                _2378 = _2379;
                _2371 = _2372;
                _2364 = _2365;
                _2362 = _2353;
            }
            float4 _1395 = _161.u_MvpF * float4((_2362.x - 0.5) * _161.sizeF.x, 0.0, (_2362.y - 0.5) * _161.sizeF.y, 1.0);
            float3x3 _1404 = float3x3(_161.ndcToUv[0].xyz, _161.ndcToUv[1].xyz, _161.ndcToUv[2].xyz);
            float2 _1422 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_1395.xy / float2(_1395.w), 1.0)).xy));
            float4 _1431 = u_CamY.sample(u_CamYSmplr, _1422);
            float _1432 = _1431.x;
            float4 _1435 = u_CamC.sample(u_CamCSmplr, _1422);
            float2 _1438 = _1435.xy - float2(0.5);
            float _1441 = _1438.y;
            float _1446 = _1438.x;
            float3 _1461 = fast::clamp(float3(_1432 + (1.401999950408935546875 * _1441), (_1432 - (0.3441359996795654296875 * _1446)) - (0.71413600444793701171875 * _1441), _1432 + (1.77199995517730712890625 * _1446)), float3(0.0), float3(1.0));
            float3 _2385;
            if (_2364 > 0.0)
            {
                float2 _767 = float2(_2364, _2364 * _2371);
                float2 _771 = _767 * 2.0;
                float2 _772 = _2362 - _771;
                float4 _1482 = _161.u_MvpF * float4((_772.x - 0.5) * _161.sizeF.x, 0.0, (_772.y - 0.5) * _161.sizeF.y, 1.0);
                float2 _1509 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_1482.xy / float2(_1482.w), 1.0)).xy));
                float4 _1518 = u_CamY.sample(u_CamYSmplr, _1509);
                float _1519 = _1518.x;
                float2 _1525 = u_CamC.sample(u_CamCSmplr, _1509).xy - float2(0.5);
                float _1528 = _1525.y;
                float _1533 = _1525.x;
                float2 _778 = _2362 - _767;
                float4 _1569 = _161.u_MvpF * float4((_778.x - 0.5) * _161.sizeF.x, 0.0, (_778.y - 0.5) * _161.sizeF.y, 1.0);
                float2 _1596 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_1569.xy / float2(_1569.w), 1.0)).xy));
                float4 _1605 = u_CamY.sample(u_CamYSmplr, _1596);
                float _1606 = _1605.x;
                float2 _1612 = u_CamC.sample(u_CamCSmplr, _1596).xy - float2(0.5);
                float _1615 = _1612.y;
                float _1620 = _1612.x;
                float2 _784 = _2362 + _767;
                float4 _1656 = _161.u_MvpF * float4((_784.x - 0.5) * _161.sizeF.x, 0.0, (_784.y - 0.5) * _161.sizeF.y, 1.0);
                float2 _1683 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_1656.xy / float2(_1656.w), 1.0)).xy));
                float4 _1692 = u_CamY.sample(u_CamYSmplr, _1683);
                float _1693 = _1692.x;
                float2 _1699 = u_CamC.sample(u_CamCSmplr, _1683).xy - float2(0.5);
                float _1702 = _1699.y;
                float _1707 = _1699.x;
                float2 _791 = _2362 + _771;
                float4 _1743 = _161.u_MvpF * float4((_791.x - 0.5) * _161.sizeF.x, 0.0, (_791.y - 0.5) * _161.sizeF.y, 1.0);
                float2 _1770 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_1743.xy / float2(_1743.w), 1.0)).xy));
                float4 _1779 = u_CamY.sample(u_CamYSmplr, _1770);
                float _1780 = _1779.x;
                float2 _1786 = u_CamC.sample(u_CamCSmplr, _1770).xy - float2(0.5);
                float _1789 = _1786.y;
                float _1794 = _1786.x;
                float3 _796 = ((((_1461 + fast::clamp(float3(_1519 + (1.401999950408935546875 * _1528), (_1519 - (0.3441359996795654296875 * _1533)) - (0.71413600444793701171875 * _1528), _1519 + (1.77199995517730712890625 * _1533)), float3(0.0), float3(1.0))) + fast::clamp(float3(_1606 + (1.401999950408935546875 * _1615), (_1606 - (0.3441359996795654296875 * _1620)) - (0.71413600444793701171875 * _1615), _1606 + (1.77199995517730712890625 * _1620)), float3(0.0), float3(1.0))) + fast::clamp(float3(_1693 + (1.401999950408935546875 * _1702), (_1693 - (0.3441359996795654296875 * _1707)) - (0.71413600444793701171875 * _1702), _1693 + (1.77199995517730712890625 * _1707)), float3(0.0), float3(1.0))) + fast::clamp(float3(_1780 + (1.401999950408935546875 * _1789), (_1780 - (0.3441359996795654296875 * _1794)) - (0.71413600444793701171875 * _1789), _1780 + (1.77199995517730712890625 * _1794)), float3(0.0), float3(1.0))) * 0.20000000298023223876953125;
                float3 _2386;
                if (_2378 > 0.0)
                {
                    float2 _805 = in.v_Uv + float2(0.0, _2378);
                    float2 _809 = float2(0.300000011920928955078125 * _2364, 0.0);
                    float4 _1830 = _161.u_MvpF * float4((_805.x - 0.5) * _161.sizeF.x, 0.0, (_805.y - 0.5) * _161.sizeF.y, 1.0);
                    float2 _1857 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_1830.xy / float2(_1830.w), 1.0)).xy));
                    float4 _1866 = u_CamY.sample(u_CamYSmplr, _1857);
                    float _1867 = _1866.x;
                    float2 _1873 = u_CamC.sample(u_CamCSmplr, _1857).xy - float2(0.5);
                    float _1876 = _1873.y;
                    float _1881 = _1873.x;
                    float2 _815 = _805 - _809;
                    float4 _1917 = _161.u_MvpF * float4((_815.x - 0.5) * _161.sizeF.x, 0.0, (_815.y - 0.5) * _161.sizeF.y, 1.0);
                    float2 _1944 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_1917.xy / float2(_1917.w), 1.0)).xy));
                    float4 _1953 = u_CamY.sample(u_CamYSmplr, _1944);
                    float _1954 = _1953.x;
                    float2 _1960 = u_CamC.sample(u_CamCSmplr, _1944).xy - float2(0.5);
                    float _1963 = _1960.y;
                    float _1968 = _1960.x;
                    float2 _820 = _805 + _809;
                    float4 _2004 = _161.u_MvpF * float4((_820.x - 0.5) * _161.sizeF.x, 0.0, (_820.y - 0.5) * _161.sizeF.y, 1.0);
                    float2 _2031 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_2004.xy / float2(_2004.w), 1.0)).xy));
                    float4 _2040 = u_CamY.sample(u_CamYSmplr, _2031);
                    float _2041 = _2040.x;
                    float2 _2047 = u_CamC.sample(u_CamCSmplr, _2031).xy - float2(0.5);
                    float _2050 = _2047.y;
                    float _2055 = _2047.x;
                    float2 _826 = _809.yx;
                    float2 _827 = _805 - _826;
                    float4 _2091 = _161.u_MvpF * float4((_827.x - 0.5) * _161.sizeF.x, 0.0, (_827.y - 0.5) * _161.sizeF.y, 1.0);
                    float2 _2118 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_2091.xy / float2(_2091.w), 1.0)).xy));
                    float4 _2127 = u_CamY.sample(u_CamYSmplr, _2118);
                    float _2128 = _2127.x;
                    float2 _2134 = u_CamC.sample(u_CamCSmplr, _2118).xy - float2(0.5);
                    float _2137 = _2134.y;
                    float _2142 = _2134.x;
                    float2 _834 = _805 + _826;
                    float4 _2178 = _161.u_MvpF * float4((_834.x - 0.5) * _161.sizeF.x, 0.0, (_834.y - 0.5) * _161.sizeF.y, 1.0);
                    float2 _2205 = float2(1.0) - abs(float2(1.0) - abs((_1404 * float3(_2178.xy / float2(_2178.w), 1.0)).xy));
                    float4 _2214 = u_CamY.sample(u_CamYSmplr, _2205);
                    float _2215 = _2214.x;
                    float2 _2221 = u_CamC.sample(u_CamCSmplr, _2205).xy - float2(0.5);
                    float _2224 = _2221.y;
                    float _2229 = _2221.x;
                    float3 _841 = _796 + (fast::clamp(float3(_1867 + (1.401999950408935546875 * _1876), (_1867 - (0.3441359996795654296875 * _1881)) - (0.71413600444793701171875 * _1876), _1867 + (1.77199995517730712890625 * _1881)), float3(0.0), float3(1.0)) - ((((fast::clamp(float3(_1954 + (1.401999950408935546875 * _1963), (_1954 - (0.3441359996795654296875 * _1968)) - (0.71413600444793701171875 * _1963), _1954 + (1.77199995517730712890625 * _1968)), float3(0.0), float3(1.0)) + fast::clamp(float3(_2041 + (1.401999950408935546875 * _2050), (_2041 - (0.3441359996795654296875 * _2055)) - (0.71413600444793701171875 * _2050), _2041 + (1.77199995517730712890625 * _2055)), float3(0.0), float3(1.0))) + fast::clamp(float3(_2128 + (1.401999950408935546875 * _2137), (_2128 - (0.3441359996795654296875 * _2142)) - (0.71413600444793701171875 * _2137), _2128 + (1.77199995517730712890625 * _2142)), float3(0.0), float3(1.0))) + fast::clamp(float3(_2215 + (1.401999950408935546875 * _2224), (_2215 - (0.3441359996795654296875 * _2229)) - (0.71413600444793701171875 * _2224), _2215 + (1.77199995517730712890625 * _2229)), float3(0.0), float3(1.0))) * 0.25));
                    _2386 = fast::max(_841, float3(0.0));
                }
                else
                {
                    _2386 = _796;
                }
                _2385 = _2386;
            }
            else
            {
                _2385 = _1461;
            }
            out.o_Color = float4((_2385 * _2388) * _621, _621);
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
