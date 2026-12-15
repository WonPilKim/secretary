# 말비서 R8 규칙
# Firebase, OkHttp, Compose, DataStore 등 라이브러리는 각자 필요한 규칙을 함께 제공한다(consumer rules).
# 앱 코드는 리플렉션을 쓰지 않고(Firestore 는 문서 필드를 직접 읽고 씀) 매니페스트의
# Activity·Receiver·Provider 는 R8 이 자동으로 남긴다.

# Play Console 비정상 종료 보고서에서 줄 번호를 볼 수 있게
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# Kotlin 메타데이터·제네릭·어노테이션 정보 유지 (코루틴·Compose 안전용)
-keepattributes Signature,*Annotation*,InnerClasses,EnclosingMethod

# 라이브러리(Firebase 내부 통신 등)가 선택적으로 참조하는 클래스(없어도 정상 동작)
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
