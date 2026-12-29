#include <jni.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include "app.h"

// Pass the command line as bytes, not JNI modified UTF-8. Ruby paths, scripts
// and user arguments may contain supplementary Unicode characters.
static int set_arg(JNIEnv *env, jobjectArray args, int index, const char *value) {
    jsize size = (jsize)strlen(value);
    jbyteArray bytes = (*env)->NewByteArray(env, size);
    if (!bytes) return 0;
    (*env)->SetByteArrayRegion(env, bytes, 0, size, (const jbyte *)value);
    (*env)->SetObjectArrayElement(env, args, index, bytes);
    (*env)->DeleteLocalRef(env, bytes);
    return !(*env)->ExceptionCheck(env);
}

static int boot(JNIEnv *env, int argc, char **argv) {
    jclass loaders = (*env)->FindClass(env, "java/lang/ClassLoader");
    if (!loaders) return 1;
    jmethodID system = (*env)->GetStaticMethodID(env, loaders, "getSystemClassLoader", "()Ljava/lang/ClassLoader;");
    if (!system) return 1;
    jobject loader = (*env)->CallStaticObjectMethod(env, loaders, system);
    if (!loader) return 1;
    jclass bridge = (*env)->DefineClass(env, "hgb/Bridge", loader, (const jbyte *)bridge_class, sizeof(bridge_class));
    if (!bridge) return 1;
    if (!register_methods(env, bridge)) return 1;
    jmethodID run = (*env)->GetStaticMethodID(env, bridge, "run", "([[B)V");
    if (!run) return 1;
    jclass bytes = (*env)->FindClass(env, "[B");
    if (!bytes) return 1;
    jobjectArray args = (*env)->NewObjectArray(env, argc + 2, bytes, NULL);
    if (!args || !set_arg(env, args, 0, "-e") || !set_arg(env, args, 1, startup) || !set_arg(env, args, 2, "--")) return 1;
    for (int i = 1; i < argc; i++) {
        if (!set_arg(env, args, i + 2, argv[i])) return 1;
    }
    (*env)->CallStaticVoidMethod(env, bridge, run, args);
    return (*env)->ExceptionCheck(env) ? 1 : 0;
}

int main(int argc, char **argv) {
    if (chdir(root) != 0) { perror(root); return 1; }
    JavaVMInitArgs init = {
        .version = JNI_VERSION_1_8,
        .options = options,
        .nOptions = sizeof(options) / sizeof(options[0]),
    };
    JavaVM *vm;
    JNIEnv *env;
    jint rc = JNI_CreateJavaVM(&vm, (void **)&env, &init);
    if (rc != JNI_OK) {
        fprintf(stderr, "hgb: JVM initialization failed (%d)\n", rc);
        return 1;
    }
    int status = boot(env, argc, argv);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionDescribe(env);
    (*vm)->DestroyJavaVM(vm);
    return status;
}
