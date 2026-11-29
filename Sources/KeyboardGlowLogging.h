#pragma once

#import <Foundation/Foundation.h>

// 调试日志工具：写文件 + 告警 + 去重。
// 开关：偏好域 "debug"（BOOL，默认 NO）。开启后 keyboardglow_log 写文件，keyboardglow_logOnce 对同一 key 只写一次。
// 日志文件：/var/mobile/keyboardglow.log（自动换行、带时间戳与进程名）。

#ifdef __cplusplus
extern "C" {
#endif

BOOL keyboardglow_debugEnabled(void);

// 普通日志：仅 debug 开启时写入。
void keyboardglow_log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

// 去重日志：同一 key 只在本次进程生命周期内写一次；不受 debug 开关限制（告警用途）。
void keyboardglow_logOnce(NSString *key, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);

#ifdef __cplusplus
}
#endif