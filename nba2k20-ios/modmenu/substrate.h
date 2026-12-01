// Minimal CydiaSubstrate header for compiling XSSModMenu.
// The real CydiaSubstrate.framework is already bundled inside the NBA 2K20
// app (the iOSGods build loads it), so at runtime the symbols resolve from
// there. This header only provides the declarations the compiler needs.
// Full upstream header: https://github.com/jeezman/CydiaSubstrate (substrate.h)

#ifndef SUBSTRATE_H
#define SUBSTRATE_H

#ifdef __cplusplus
extern "C" {
#endif

// Hook a C/C++ function: replaces *symbol with hook, stores the original in *old.
void MSHookFunction(void *symbol, void *hook, void **old);

// Hook an Objective-C method.
void MSHookMessageEx(Class _class, SEL message, IMP hook, IMP *old);

// Patch memory at address with data of size.
void MSHookMemory(void *address, const void *data, size_t size);

#ifdef __cplusplus
}
#endif

#endif // SUBSTRATE_H
