import Foundation
import os

private enum InterfaceLanguage: String {
    case zh, en, es, ja, ko

    static func resolve(_ requested: String) -> Self {
        let candidates = requested == "system" ? Locale.preferredLanguages : [requested]
        for tag in candidates {
            let base = tag.prefix { $0 != "-" && $0 != "_" }.lowercased()
            if let language = Self(rawValue: base) { return language }
        }
        return .en
    }
}

// Key handling and the menu bar may ask for labels while preferences change.
private let chosenLanguage = OSAllocatedUnfairLock(initialState: ("system", InterfaceLanguage.resolve("system")))

var languageChoice: String {
    get { chosenLanguage.withLock { $0.0 } }
    set {
        let language = InterfaceLanguage.resolve(newValue)
        chosenLanguage.withLock { $0 = (newValue, language) }
    }
}

func L(_ zh: String, _ en: String) -> String {
    switch chosenLanguage.withLock({ $0.1 }) {
    case .zh: return zh
    case .en: return en
    case .es: return translations[zh]?.es ?? en
    case .ja: return translations[zh]?.ja ?? en
    case .ko: return translations[zh]?.ko ?? en
    }
}

private typealias Translation = (es: String, ja: String, ko: String)
private let translations: [String: Translation] = {
    var table: [String: Translation] = [:]
    for row in translationRows.split(separator: "\n") {
        let fields = row.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 4 else { continue }
        table[fields[0]] = (fields[1], fields[2], fields[3])
    }
    return table
}()

// Chinese lookup key | Spanish | Japanese | Korean. Spaces in suffixes matter.
private let translationRows = """
网格|Cuadrícula|グリッド|격자
分列|Columnas|列|열
分行|Filas|行|행
侧栏|Lateral|サイド|사이드
关闭|Cerrar|閉じる|닫기
设为主窗口|Hacer principal|メインにする|기본 창으로 지정
退出专注|Salir de concentración|集中を終了|집중 모드 종료
专注|Concentración|集中|집중
下一屏|Siguiente pantalla|次の画面|다음 화면
移至屏幕|Mover a|画面に移動|다른 화면으로 이동
始终悬浮|Flotar siempre|常にフロート|항상 띄우기
平铺|Organizar|タイル表示|타일 배치
悬浮|Flotar|フロート|띄우기
 个空位| libres| 枠空き|개 남음
加入堆叠|Apilar encima|重ねる|위에 쌓기
交换窗口|Intercambiar ventanas|ウインドウを入れ替える|창 맞바꾸기
下一个|Siguiente|次へ|다음
上一个|Anterior|前へ|이전
移到这里|Mover aquí|ここに移動|여기로 이동
这个窗口无法关闭|Esta ventana no se puede cerrar|このウインドウは閉じられません|이 창을 닫을 수 없습니다
空间不足，已悬浮|No hay espacio. Ventana flotante|スペース不足のためフロート表示|공간이 부족해 창을 띄웠습니다
当前屏幕已满|Pantalla llena|画面に空きがない場合|화면이 가득 찬 경우
已重新平铺|Ventanas reorganizadas|再配置しました|창을 다시 배치했습니다
窗口已就位|Todo está en su sitio|配置済みです|이미 배치되어 있습니다
切换窗口|Cambiar de ventana|ウインドウを切り替える|창 전환
堆叠|Pila|スタック|스택
最小化的窗口|Ventanas minimizadas|最小化したウインドウ|최소화된 창
选择|Seleccionar|選択|선택
切换|Cambiar|切り替え|전환
取消|Cancelar|キャンセル|취소
正在打开应用并排列窗口…|Abriendo apps y organizando ventanas…|アプリを開いてウインドウを配置中…|앱을 열고 창을 배치하는 중…
显示桌面|Mostrar escritorio|デスクトップを表示|데스크탑 보기

开启或暂停平铺|Activar o pausar la organización|自動配置の開始と一時停止|자동 배치 시작 또는 일시 정지
快捷键速查表|Guía de atajos|ショートカット一覧|단축키 목록
向左交换或跨屏|Intercambiar o mover a la izquierda|左へ入れ替え・移動|왼쪽으로 교환 또는 이동
向右交换或跨屏|Intercambiar o mover a la derecha|右へ入れ替え・移動|오른쪽으로 교환 또는 이동
向上交换或跨屏|Intercambiar o mover arriba|上へ入れ替え・移動|위로 교환 또는 이동
向下交换或跨屏|Intercambiar o mover abajo|下へ入れ替え・移動|아래로 교환 또는 이동
下一个窗口|Ventana siguiente|次のウインドウ|다음 창
上一个窗口|Ventana anterior|前のウインドウ|이전 창
堆叠中的下一个|Siguiente en la pila|スタック内の次のウインドウ|스택의 다음 창
堆叠中的上一个|Anterior en la pila|スタック内の前のウインドウ|스택의 이전 창
反向切换窗口|Cambiar en orden inverso|逆順で切り替える|역순으로 창 전환
放大窗口|Ampliar ventana|ウインドウを拡大|창 확대
缩小窗口|Reducir ventana|ウインドウを縮小|창 축소
重置窗口尺寸|Restablecer tamaños|サイズをリセット|창 크기 재설정
网格布局|Cuadrícula|グリッド|격자
分列布局|Columnas|列|열
分行布局|Filas|行|행
侧栏布局|Lateral|サイド|사이드
每屏窗口数|Ventanas por pantalla|画面ごとのウインドウ数|화면당 창 개수
悬浮或重新平铺|Flotar u organizar|フロートとタイル表示を切り替え|창 띄우기 또는 타일 배치
始终悬浮同类窗口|Flotar siempre las ventanas similares|同種のウインドウを常にフロート|비슷한 창 항상 띄우기
专注模式|Concentración|集中モード|집중 모드
防窥模式|Privacidad|のぞき見防止|엿보기 방지
纯净空间|Escritorio limpio|クリーン表示|깔끔한 화면
重新平铺|Reorganizar|再配置|다시 배치
安全输入已开启，快捷键暂时停用|Atajos en pausa por la entrada segura|セキュア入力中はショートカットを一時停止します|보안 입력 중에는 단축키가 일시 정지됩니다
无法监听快捷键|No se pueden registrar los atajos|ショートカットを登録できません|단축키를 등록할 수 없습니다
部分快捷键已被占用|Algunos atajos ya están en uso|一部のショートカットは使用中です|일부 단축키가 이미 사용 중입니다
macOS 保留|Reservado por macOS|macOS が予約済み|macOS에서 예약됨
其他应用已占用|En uso por otra app|別のアプリが使用中|다른 앱에서 사용 중
请按下修饰键和数字 1 到 5 中的任一个|Pulsa una tecla modificadora y un número del 1 al 5|修飾キーと数字の 1〜5 のいずれかを押してください|보조 키와 숫자 1~5 중 하나를 누르세요
请加上 ⌃、⌥ 或 ⌘|Incluye ⌃, ⌥ o ⌘|⌃、⌥、⌘ のいずれかを追加してください|⌃, ⌥ 또는 ⌘ 키를 추가하세요
正在检查菜单快捷键…|Comprobando atajos de menús…|メニューのショートカットを確認中…|메뉴 단축키 확인 중…
将停用冲突的快捷键|Se desactivarán los atajos en conflicto|重複するショートカットを無効にします|충돌하는 단축키가 꺼집니다
应用菜单已使用|También se usa en menús|アプリのメニューで使用中|앱 메뉴에서 사용 중
可能影响特殊字符输入|Puede interferir con los caracteres especiales|特殊文字の入力に影響する場合があります|특수 문자 입력에 영향을 줄 수 있습니다
常用|General|一般|일반
移动|Mover|移動|이동
调整大小|Cambiar tamaño|サイズ変更|크기 조절
布局|Distribución|レイアウト|레이아웃
窗口模式|Modos de ventana|ウインドウモード|창 모드
工作场景|Espacios de trabajo|作業セット|작업 세트
未设置|Sin asignar|未設定|설정 안 됨
按 Esc 或点按任意位置关闭|Pulsa Esc o haz clic para cerrar|Esc またはクリックで閉じる|Esc를 누르거나 아무 곳이나 클릭하여 닫기
键盘快捷键|Atajos de teclado|キーボードショートカット|키보드 단축키
默认修饰键|Modificadores|デフォルトの修飾キー|기본 보조 키
显示速查表|Mostrar guía|一覧を表示|단축키 목록 보기
全部还原|Restablecer todo|すべてリセット|모두 재설정
点按快捷键进行修改。更换默认修饰键会保留单独修改过的快捷键。|Haz clic en un atajo para editarlo. Cambiar los modificadores no afecta a los atajos personalizados.|クリックして変更します。デフォルトの修飾キーを変更しても個別に設定したキーは保持されます。|단축키를 클릭해 변경하세요. 기본 보조 키를 변경해도 개별 지정한 단축키는 유지됩니다.
还原所有快捷键？|¿Restablecer todos los atajos?|すべてのショートカットをリセットしますか？|모든 단축키를 재설정할까요?
还原|Restablecer|リセット|재설정
自定义组合键和工作场景快捷键将被清除。|Se borrarán los atajos personalizados y los de los espacios de trabajo.|カスタムショートカットと作業セットのショートカットが消去されます。|사용자 지정 단축키와 작업 세트 단축키가 삭제됩니다.
反向切换|Orden inverso|逆順|역순
请按组合键…|Pulsa las teclas…|キーを押してください…|키 조합을 누르세요…
恢复默认|Restaurar valor por omisión|デフォルトに戻す|기본값 복원
Esc 取消，Delete 停用|Esc para cancelar. Suprimir para desactivar.|Esc でキャンセル、Delete で無効化|Esc로 취소, Delete로 끄기
停用|Desactivar|無効にする|끄기
仍然使用|Usar igualmente|そのまま使用|계속 사용
可用组合|Sugerencias|候補|추천 조합

功能导览|Explorar|機能ガイド|기능 둘러보기
预览窗口操作|Vista previa de controles|ウインドウ操作をプレビュー|창 조작 미리 보기
通用|General|一般|일반
启动、语言与外观|Inicio, idioma y aspecto|起動、言語、外観|시작, 언어 및 모양
分屏、比例与间距|Mosaico, proporciones y espacio|配置、比率、間隔|분할, 비율 및 간격
屏幕边距|Márgenes|画面の余白|화면 여백
为工具栏留出空间|Reservar espacio para barras|ツールバーの余白を確保|도구 막대 공간 확보
高亮|Resaltado|強調表示|강조 표시
窗口边框与柔光|Bordes y resplandor|枠線と光彩|창 테두리 및 빛 효과
防窥与演示模式|Privacidad y presentación|のぞき見防止とプレゼン|엿보기 방지 및 프레젠테이션
鼠标|Ratón|マウス|마우스
快捷操作与悬停激活|Acciones rápidas y puntero|クイック操作とポインタ|빠른 동작 및 마우스 오버
键盘|Teclado|キーボード|키보드
快捷键与速查表|Atajos y guía rápida|ショートカットと一覧|단축키 및 목록
应用|Apps|アプリ|앱
排除、悬浮与最小尺寸|Exclusiones, flotación y tamaño|除外、フロート、最小サイズ|제외, 띄우기 및 최소 크기
保存与恢复窗口组合|Guardar y restaurar grupos|ウインドウ配置の保存と復元|창 조합 저장 및 복원
使用统计|Actividad|アクティビティ|사용 통계
本周分屏记录|Ventanas de esta semana|今週の配置履歴|이번 주 창 배치
关于|Acerca de|このアプリについて|정보
版本与隐私|Versión y privacidad|バージョンとプライバシー|버전 및 개인정보 보호
演示 教程|Demostración tutorial guía|デモ チュートリアル|데모 사용법
自动平铺 登录 图标 辅助功能 权限 主题 浅色 深色 欢迎|Automático iniciar sesión icono accesibilidad acceso tema claro oscuro bienvenida|自動配置 ログイン アイコン アクセシビリティ 許可 テーマ ライト ダーク ようこそ|자동 배치 로그인 아이콘 손쉬운 사용 권한 테마 라이트 다크 환영
主窗口 网格 分栏 分行 侧栏 新窗口 堆叠 窗口数量 显示器 跨屏|Principal cuadrícula columnas filas lateral nuevas ventanas pila cantidad pantalla|メイン グリッド 列 行 サイド 新規ウインドウ スタック 数 画面 ディスプレイ 移動|기본 창 격자 열 행 사이드 새 창 스택 개수 디스플레이 이동
边缘 预留 屏幕 顶部 底部|Borde reservar pantalla arriba abajo|端 余白 画面 上 下|가장자리 여백 화면 위 아래
颜色 粗细 轮廓|Color grosor contorno|色 太さ 枠線|색상 두께 윤곽선
暗度 模糊 背景 纯净空间 放大|Oscurecer desenfocar fondo escritorio limpio ampliar|暗さ ぼかし 背景 クリーン表示 拡大|어둡게 흐리게 배경 깔끔한 화면 확대
拖动 交换 调节大小 指针|Arrastrar intercambiar cambiar tamaño puntero|ドラッグ 入れ替え サイズ変更 ポインタ|드래그 교환 크기 조절 포인터
冲突 前缀 组合键 重置|Conflicto modificadores combinación restablecer|競合 修飾キー キーの組み合わせ リセット|충돌 보조 키 조합 재설정
规则 学习 忽略 浮动 对话框|Reglas aprender ignorar flotar diálogo|ルール 学習 無視 フロート ダイアログ|규칙 학습 무시 띄우기 대화상자
桌面 打开 应用方案|Escritorio abrir grupo apps|デスクトップ 開く アプリ セット|데스크탑 열기 앱 세트
次数 节省 时间 数据|Contador ahorro tiempo datos|回数 節約 時間 データ|횟수 절약 시간 데이터
允许辅助功能|Permitir accesibilidad|アクセシビリティを許可|손쉬운 사용 허용
版本|Versión|バージョン|버전
自动管理 Mac 上的窗口布局|Organiza automáticamente las ventanas de tu Mac|Mac のウインドウを自動で配置|Mac에서 자동으로 창 배치
本机隐私|Privacidad en este Mac|この Mac のプライバシー|이 Mac의 개인정보 보호
辅助功能用于识别和调整窗口。无需录屏权限。|Accesibilidad permite identificar y organizar ventanas. No hace falta grabar la pantalla.|ウインドウの識別と配置にアクセシビリティを使います。画面収録の許可は不要です。|손쉬운 사용 권한으로 창을 인식하고 배치합니다. 화면 기록 권한은 필요하지 않습니다.
布局、规则和使用统计仅保存在本机。|Las distribuciones, las reglas y la actividad solo se guardan en este Mac.|レイアウト、ルール、使用統計はこの Mac にのみ保存されます。|레이아웃, 규칙 및 사용 통계는 이 Mac에만 저장됩니다.
永久悬浮规则会保存你确认的标题前缀。|Las reglas de flotación permanente guardan el prefijo del título que confirmes.|常にフロートするルールには、確認したタイトルの先頭部分が保存されます。|항상 띄우기 규칙에는 확인한 창 제목의 앞부분이 저장됩니다.
重新打开欢迎向导|Volver a abrir la guía de inicio|開始ガイドをもう一度開く|시작 안내 다시 열기
搜索设置|Buscar ajustes|設定を検索|설정 검색
清除搜索|Borrar búsqueda|検索をクリア|검색 지우기
未找到匹配的设置|Sin ajustes coincidentes|一致する設定がありません|일치하는 설정이 없습니다
自动填满空位|Llenar los huecos automáticamente|空いた場所を自動で埋める|빈 공간 자동 채우기
切换分屏布局|Cambiar la distribución|レイアウトを切り替える|레이아웃 전환
放大当前窗口|Ampliar la ventana activa|使用中のウインドウを拡大|현재 창 확대
切换同一格中的窗口|Alternar ventanas en una pila|スタック内で切り替える|스택 안에서 창 전환
让窗口悬浮|Hacer flotar una ventana|ウインドウをフロート表示|창 띄우기
保存常用工作场景|Guardar un espacio de trabajo|作業セットを保存|작업 세트 저장
突出当前窗口|Resaltar la ventana activa|使用中のウインドウを強調|현재 창 강조
专注于一个窗口|Llenar la pantalla con una ventana|1 つのウインドウに集中|창 하나에 집중
查看并切换窗口|Ver y cambiar ventanas|ウインドウの一覧と切り替え|창 보기 및 전환
悬停激活窗口|Activar al pasar el puntero|ポインタを重ねてアクティブにする|포인터를 올려 창 활성화
显示快捷键速查表|Mostrar la guía de atajos|ショートカット一覧を表示|단축키 목록 표시
将指针移到下方功能上预览，点按打开对应设置。|Pasa el puntero sobre una función para verla en acción. Haz clic para abrir sus ajustes.|機能にポインタを重ねるとプレビューが表示され、クリックすると設定が開きます。|기능에 포인터를 올리면 미리 볼 수 있습니다. 클릭하면 해당 설정이 열립니다.
排列窗口|Organizar|ウインドウの配置|창 배치
专注工作|Concentración|集中する|집중하기
快速切换|Navegación|すばやく切り替える|빠른 전환

自动平铺窗口|Organización automática|ウインドウの自動配置|자동 창 배치
登录时打开|Abrir al iniciar sesión|ログイン時に開く|로그인 시 열기
登录项|Ítems de inicio|ログイン項目|로그인 항목
打开系统设置…|Abrir Ajustes del Sistema…|システム設定を開く…|시스템 설정 열기…
请在系统设置的登录项中允许 FoldSpace。|Permite FoldSpace en los ítems de inicio de Ajustes del Sistema.|システム設定の「ログイン項目」で FoldSpace を許可してください。|시스템 설정의 로그인 항목에서 FoldSpace를 허용하세요.
外观|Aspecto|外観|모양
外观模式|Tema|テーマ|테마
跟随系统|Sistema|システム|시스템
浅色|Claro|ライト|라이트
深色|Oscuro|ダーク|다크
语言|Idioma|言語|언어
应用图标|Icono de la app|アプリアイコン|앱 아이콘
图标|Icono|アイコン|아이콘
使用入门|Primeros pasos|はじめに|시작하기
辅助功能权限|Acceso de accesibilidad|アクセシビリティ権限|손쉬운 사용 권한
已授权|Permitido|許可済み|허용됨
前往授权…|Conceder acceso…|アクセスを許可…|권한 허용…
欢迎向导|Guía de inicio|開始ガイド|시작 안내
打开向导|Abrir guía|ガイドを開く|안내 열기
主窗口比例|Tamaño de la ventana principal|メインウインドウの比率|기본 창 비율
每屏窗口上限|Ventanas por pantalla|画面ごとの最大数|화면당 최대 창 개수
默认布局|Distribución predeterminada|デフォルトのレイアウト|기본 레이아웃
从菜单栏为单个屏幕设置的布局和数量优先。实际数量受屏幕和窗口尺寸限制。|La distribución y la cantidad elegidas en la barra de menús para cada pantalla tienen prioridad. El tamaño de la pantalla y de las ventanas determina cuántas caben.|メニューバーで画面ごとに選んだレイアウトと数が優先されます。配置できる数は画面とウインドウのサイズによって変わります。|메뉴 막대에서 화면별로 지정한 레이아웃과 개수가 우선합니다. 실제 개수는 화면과 창 크기에 따라 달라집니다.
打开更多窗口|Al abrir más ventanas|ウインドウを追加するとき|창을 더 열 때
新窗口位置|Ubicación de ventanas nuevas|新しいウインドウの位置|새 창 위치
下一个空位|Siguiente hueco|次の空き枠|다음 빈칸
主窗口位置|Posición principal|メインの位置|기본 창 위치
堆叠在当前窗口上|Apilar en la ventana activa|使用中のウインドウに重ねる|현재 창 위에 쌓기
居中悬浮|Flotar en el centro|中央にフロート表示|가운데 띄우기
移入已满的屏幕|Al mover a una pantalla llena|空きのない画面への移動|가득 찬 화면으로 이동 시
交换位置|Intercambiar posiciones|位置を入れ替える|위치 교환
堆叠在上方|Apilar encima|上に重ねる|위에 쌓기
间距|Espaciado|間隔|간격
窗口与屏幕四周|Ventanas y bordes de pantalla|ウインドウ間と画面の端|창 사이 및 화면 가장자리
适配高亮效果后的间距|Espaciado con resaltado|強調表示に合わせた間隔|강조 표시 적용 후 간격
显示器|Pantalla|ディスプレイ|디스플레이
所有屏幕使用相同边距|Igual en todas las pantallas|すべての画面で同じ余白を使う|모든 화면에 같은 여백 사용
顶部|Arriba|上|위
底部|Abajo|下|아래
左侧|Izquierda|左|왼쪽
右侧|Derecha|右|오른쪽
清除预留空间|Borrar márgenes|余白をクリア|여백 지우기
为第三方工具栏预留空间|Reservar espacio para otras barras|他社製ツールバーの余白を確保|타사 도구 막대 공간 확보
系统菜单栏和程序坞占用的空间已自动扣除。|Ya se ha reservado espacio para la barra de menús y el Dock de macOS.|macOS のメニューバーと Dock の領域は自動的に除外されます。|macOS 메뉴 막대와 Dock이 차지하는 공간은 이미 제외됩니다.
未检测到屏幕|No se detecta ninguna pantalla|画面が見つかりません|디스플레이가 감지되지 않았습니다

台前调度已开启|Organizador visual activo|ステージマネージャがオンです|스테이지 매니저가 켜져 있습니다
自动平铺已暂停|Organización automática en pausa|自動配置を一時停止中|자동 배치 일시 정지됨
已重置尺寸|Tamaños restablecidos|サイズをリセットしました|크기를 재설정했습니다
已达最大尺寸|Tamaño máximo alcanzado|最大サイズです|최대 크기입니다
已达最小尺寸|Tamaño mínimo alcanzado|最小サイズです|최소 크기입니다
没有可匹配的窗口标题|No hay un título de ventana que coincida|一致するタイトルがありません|일치하는 창 제목이 없습니다
已设为始终悬浮|La ventana flotará siempre|常にフロートするよう設定しました|항상 띄우도록 설정했습니다
始终悬浮这类窗口？|¿Hacer flotar siempre estas ventanas?|この種類のウインドウを常にフロート表示しますか？|이런 창을 항상 띄울까요?
会在本机保存上面的标题前缀。此应用中以它开头的窗口将不再参与平铺。|El prefijo del título se guardará en este Mac. Las ventanas de esta app cuyo título empiece por él quedarán fuera del mosaico.|上記のタイトルの先頭部分をこの Mac に保存します。このアプリでそれから始まるウインドウは自動配置の対象外になります。|위 제목의 앞부분을 이 Mac에 저장합니다. 이 앱에서 해당 문구로 시작하는 창은 자동 배치에서 제외됩니다.
目标屏幕空间不足|Falta espacio en la pantalla de destino|移動先の画面に十分なスペースがありません|대상 화면의 공간이 부족합니다
目标屏幕已满|La pantalla de destino está llena|移動先の画面に空きがありません|대상 화면이 가득 찼습니다

窗口可用区域|Área disponible|使用可能な領域|사용 가능한 영역
高亮方式|Resaltado|強調表示|강조 방식
无|Ninguno|なし|없음
当前窗口边框|Borde activo|使用中の枠線|현재 창 테두리
所有窗口边框|Todos los bordes|すべての枠線|모든 창 테두리
当前窗口柔光|Brillo activo|使用中の光彩|현재 창 빛 효과
边框粗细|Grosor del borde|枠線の太さ|테두리 두께
颜色|Color|カラー|색상
系统强调色|Acento del sistema|システムのアクセントカラー|시스템 강조 색상
自定义颜色|Color personalizado|カスタムカラー|사용자 설정 색상
调暗程度|Atenuación|暗さ|어두운 정도
模糊其他窗口|Desenfocar las demás ventanas|ほかのウインドウをぼかす|다른 창 흐리게
视觉遮罩仅辅助专注。共享屏幕前请检查实际画面。|La atenuación es una ayuda visual. Comprueba qué verán los demás antes de compartir la pantalla.|暗くする機能は集中を助けるためのものです。画面共有の前に相手に見える内容を確認してください。|화면을 어둡게 하는 기능은 집중을 돕습니다. 화면 공유 전에 상대방에게 보이는 내용을 확인하세요.
还原桌面|Restaurar escritorio|デスクトップを復元|데스크탑 복원
开启|Iniciar|開始|시작
背景|Fondo|背景|배경
石墨|Grafito|グラファイト|그래파이트
薄雾|Niebla|ミスト|안개
岩石|Piedra|ストーン|스톤
切换专注模式|Alternar concentración|集中モードを切り替える|집중 모드 전환
让当前窗口占满可用区域，再按一次还原。|La ventana activa ocupa toda el área disponible. Vuelve a pulsar para restaurarla.|使用中のウインドウが画面いっぱいに広がります。もう一度押すと元に戻ります。|현재 창으로 사용 가능한 영역을 채웁니다. 다시 누르면 복원됩니다.
窗口上方显示快捷操作|Acciones rápidas sobre las ventanas|ウインドウ上部にクイック操作を表示|창 위에 빠른 동작 표시
将指针停在窗口上方的短线上，即可打开快捷操作栏。|Deja el puntero sobre la línea que hay encima de la ventana para abrir la barra de acciones.|ウインドウ上部の短い線にポインタを重ねると、クイック操作バーが開きます。|창 위의 짧은 선에 포인터를 올리면 빠른 동작 막대가 열립니다.
拖动操作|Arrastrar|ドラッグ操作|드래그 동작
按住 ⌘ 拖到另一个窗口|Arrastra con ⌘ a otra ventana|⌘ を押しながらほかのウインドウへ|⌘를 누르고 다른 창으로 드래그
按住 ⌥⌘ 拖到另一格|Arrastra con ⌥⌘ a otra celda|⌥⌘ を押しながらほかの枠へ|⌥⌘를 누르고 다른 칸으로 드래그
联动缩放|Redimensionar en grupo|隣のサイズも変更|인접 창 크기 조절
拖动窗口之间的边缘|Arrastra el borde compartido|境界をドラッグ|창 사이 경계 드래그
跨屏移动|Cambiar de pantalla|画面間の移動|화면 간 이동
拖到另一块屏幕|Arrastra a otra pantalla|ほかの画面へドラッグ|다른 화면으로 드래그

不参与平铺的应用|Apps excluidas del mosaico|自動配置しないアプリ|자동 배치에서 제외할 앱
从应用程序中选择…|Elegir de Aplicaciones…|アプリケーションから選択…|응용 프로그램에서 선택…
默认排除|Exclusiones predeterminadas|デフォルトで除外|기본 제외 목록
恢复默认排除项|Restaurar exclusiones predeterminadas|デフォルトの除外項目を復元|기본 제외 목록 복원
暂无悬浮规则|Sin reglas de flotación|フロートのルールはありません|창 띄우기 규칙 없음
移除|Eliminar|削除|제거
始终悬浮的窗口|Ventanas siempre flotantes|常にフロートするウインドウ|항상 띄울 창
选中目标窗口，按住 ⌥ 点按快捷操作栏的悬浮按钮，或使用快捷键。|Selecciona una ventana y pulsa ⌥ al hacer clic en Flotar en la barra de acciones, o usa el atajo.|ウインドウを選択し、操作バーで ⌥ を押しながら「フロート」をクリックするか、ショートカットを使用します。|창을 선택한 뒤 ⌥를 누른 상태로 빠른 동작 막대에서 띄우기를 클릭하거나 단축키를 사용하세요.
已学习的最小尺寸|Tamaños mínimos aprendidos|学習済みの最小サイズ|학습한 최소 크기
尚未记录最小尺寸|No hay tamaños mínimos registrados|最小サイズの記録はありません|기록된 최소 크기 없음
忘记|Olvidar|記録を消す|기록 삭제
不再学习|No aprender|学習しない|학습 안 함
忘记全部尺寸|Olvidar todos los tamaños|すべてのサイズを消去|모든 크기 기록 삭제
不学习最小尺寸|No aprender tamaños de estas apps|最小サイズを学習しないアプリ|최소 크기를 학습하지 않을 앱
恢复学习|Volver a aprender|学習を再開|학습 재개
部分应用缺少标识符，已跳过。|Se omitieron algunas apps sin identificador.|識別子がない一部のアプリをスキップしました。|식별자가 없는 일부 앱을 건너뛰었습니다.
不限|Sin límite|制限なし|제한 없음
已排列窗口|Ventanas organizadas|配置したウインドウ|배치한 창
预计节省时间|Tiempo ahorrado estimado|推定節約時間|예상 절약 시간
本周|Esta semana|今週|이번 주
按手动排列每个窗口约需 3 秒估算。|El cálculo presupone 3 segundos para colocar cada ventana a mano.|手動で 1 つのウインドウを配置する時間を約 3 秒として計算しています。|창 하나를 직접 배치하는 데 약 3초가 걸린다고 가정합니다.
常用操作|Acciones más usadas|よく使う操作|자주 쓰는 동작
试试这个快捷键|Prueba este atajo|このショートカットを試す|이 단축키를 사용해 보세요
记录使用次数|Contar actividad|使用回数を記録|사용 횟수 기록
重置统计…|Restablecer actividad…|統計をリセット…|통계 재설정…
仅在本机保存操作次数。关闭后已有记录会保留。|Solo se guardan los recuentos en este Mac. Si lo desactivas, conservarás los registros actuales.|操作回数のみをこの Mac に保存します。オフにしても以前の記録は残ります。|이 Mac에 동작 횟수만 저장합니다. 꺼도 기존 기록은 유지됩니다.
清除全部使用统计？|¿Borrar todos los datos de actividad?|すべての使用統計を消去しますか？|모든 사용 통계를 지울까요?
重置|Restablecer|リセット|재설정
秒|s|秒|초
分钟|min|分|분
小时|h|時間|시간

让窗口自动排好|Tus ventanas se organizan solas|ウインドウを自動で整列|창이 자동으로 정리됩니다
选一个起始布局。打开新窗口时自动分屏，关闭时其余窗口补位。|Elige una distribución inicial. Las ventanas se colocan al abrirse y ocupan el espacio libre al cerrarse otras.|最初のレイアウトを選んでください。ウインドウを開くと自動で並び、閉じるとほかのウインドウが空いた場所を埋めます。|시작 레이아웃을 선택하세요. 새 창을 열면 자동으로 배치되고 창을 닫으면 나머지 창이 빈자리를 채웁니다.
已获得辅助功能权限|Accesibilidad activada|アクセシビリティを許可しました|손쉬운 사용이 허용되었습니다
允许移动和调整窗口|Permitir la gestión de ventanas|ウインドウの移動とサイズ変更を許可|창 이동 및 크기 조절 허용
1  在「系统设置 → 隐私与安全性 → 辅助功能」中开启 FoldSpace。|1  Activa FoldSpace en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad.|1  「システム設定 → プライバシーとセキュリティ → アクセシビリティ」で FoldSpace をオンにします。|1  시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 FoldSpace를 켜세요.
2  若列表中没有它，点「＋」选择正在使用的 FoldSpace.app。|2  Si no aparece, pulsa + y elige esta copia de FoldSpace.app.|2  一覧にない場合は「＋」をクリックし、使用中の FoldSpace.app を選択します。|2  목록에 없으면 ＋를 클릭하고 현재 사용 중인 FoldSpace.app을 선택하세요.
3  回到这里开启平铺。随时从菜单栏暂停，也可以按 ⌃⌥T。|3  Vuelve aquí para empezar. Puedes pausar desde la barra de menús o con ⌃⌥T.|3  ここに戻って自動配置を開始します。メニューバーまたは ⌃⌥T で一時停止できます。|3  여기로 돌아와 자동 배치를 시작하세요. 메뉴 막대 또는 ⌃⌥T로 일시 정지할 수 있습니다.
布局在本机计算，无需屏幕录制权限。|Todo se calcula en tu Mac. No hace falta grabar la pantalla.|配置はこの Mac で計算されます。画面収録の許可は不要です。|이 Mac에서 배치를 계산하며 화면 기록 권한은 필요하지 않습니다.
稍后设置|Configurar más tarde|あとで設定|나중에 설정
上一步|Atrás|戻る|이전
继续|Continuar|続ける|계속
开启自动平铺|Iniciar organización|自動配置を開始|자동 배치 시작
打开系统设置|Abrir Ajustes del Sistema|システム設定を開く|시스템 설정 열기

找不到场景中的应用|No se encontraron las apps de este espacio de trabajo|作業セットのアプリが見つかりません|이 작업 세트의 앱을 찾을 수 없습니다
未打开窗口|Todavía no hay ventanas|ウインドウがまだ開いていません|아직 열린 창이 없습니다
将当前屏幕上的应用、位置和分区尺寸保存为场景。打开场景时会隐藏其他应用，未保存的文件会保留。|Guarda las apps, las posiciones y los tamaños de todas las pantallas. Al abrir el espacio de trabajo, las demás apps se ocultan sin cerrarse.|各画面のアプリ、位置、タイルのサイズを作業セットに保存します。セットを開くとほかのアプリは終了せずに隠れるので、未保存の書類はそのまま残ります。|모든 화면의 앱, 위치 및 타일 크기를 작업 세트로 저장합니다. 작업 세트를 열면 다른 앱은 종료되지 않고 가려지므로 저장하지 않은 파일도 유지됩니다.
场景名称|Nombre del espacio|作業セット名|작업 세트 이름
重命名|Renombrar|名前を変更|이름 변경
保存当前布局|Guardar distribución|現在の配置を保存|현재 배치 저장
还没有工作场景|Aún no hay espacios de trabajo|作業セットがありません|아직 작업 세트가 없습니다
平铺窗口后，在上方输入名称并保存。|Organiza las ventanas, escribe un nombre arriba y guarda.|ウインドウを並べてから、上の欄に名前を入力して保存してください。|창을 배치한 다음 위에 이름을 입력하고 저장하세요.
正在使用|Activo|使用中|사용 중
布局已变更|Modificado|変更あり|배치 변경됨
打开|Abrir|開く|열기
设置快捷键|Asignar atajo|ショートカットを設定|단축키 설정
用当前布局更新|Actualizar con la distribución actual|現在の配置で更新|현재 배치로 업데이트
删除场景|Eliminar espacio de trabajo|作業セットを削除|작업 세트 삭제
删除这个场景？|¿Eliminar este espacio de trabajo?|この作業セットを削除しますか？|이 작업 세트를 삭제할까요?
删除|Eliminar|削除|삭제
替换场景中保存的布局？|¿Reemplazar la distribución guardada?|保存した配置を置き換えますか？|저장된 배치를 교체할까요?
更新|Actualizar|更新|업데이트

需要辅助功能权限|Se requiere acceso de accesibilidad|アクセシビリティの許可が必要です|손쉬운 사용 권한 필요
等待完成设置|Falta completar la configuración|設定の完了待ち|설정 완료 대기 중
台前调度期间已暂停|En pausa por el organizador visual|ステージマネージャのため一時停止中|스테이지 매니저로 인해 일시 정지됨
已暂停|En pausa|一時停止中|일시 정지됨
已关闭|Desactivados|オフ|꺼짐
自动平铺|Organización automática|自動配置|자동 배치
 个窗口| ventanas| ウインドウ|개 창
重置尺寸|Restablecer tamaños|サイズをリセット|크기 재설정
窗口上限|Máximo de ventanas|ウインドウ数の上限|최대 창 개수
当前屏幕与布局可容纳的窗口数|Máximo para esta distribución|この配置で使用できる最大数|이 레이아웃에 배치 가능한 최대 개수
窗口描边|Bordes|ウインドウの枠線|창 테두리
悬停激活|Activar al pasar el puntero|ポインタでアクティブにする|포인터를 올려 활성화
平铺 |Organizar |タイル表示 |타일 배치\u{20}
快捷键|Atajos de teclado|ショートカット|단축키
返回|Atrás|戻る|뒤로
打开场景会隐藏其他应用，不会退出它们。|Se ocultarán las demás apps sin cerrarlas.|作業セットを開くと、ほかのアプリは終了せずに隠れます。|작업 세트를 열면 다른 앱은 종료되지 않고 가려집니다.
保存或管理布局|Guardar o gestionar espacios|作業セットの保存と管理|작업 세트 저장 및 관리
继续设置|Continuar la configuración|設定を続ける|설정 계속하기
设置|Ajustes|設定|설정
退出|Salir|終了|종료
设置…|Ajustes…|設定…|설정…
退出 FoldSpace|Salir de FoldSpace|FoldSpace を終了|FoldSpace 종료
编辑|Edición|編集|편집
撤销|Deshacer|取り消す|실행 취소
剪切|Cortar|カット|오려두기
复制|Copiar|コピー|복사하기
粘贴|Pegar|ペースト|붙여넣기
全选|Seleccionar todo|すべてを選択|모두 선택
窗口|Ventana|ウインドウ|윈도우
FoldSpace 设置|Ajustes de FoldSpace|FoldSpace の設定|FoldSpace 설정

完成|Listo|完了|완료
重新检查|Volver a comprobar|再確認|다시 확인
申请辅助功能权限|Solicitar acceso|アクセスを要求|손쉬운 사용 권한 요청
如果开关已打开，请先重新检查。仍未识别时，移除旧条目，再用「＋」添加下方应用。|Si ya está activado, vuelve a comprobarlo. Si sigue sin detectarse, elimina la entrada anterior y añade la app de abajo con +.|スイッチがオンなら、もう一度確認してください。認識されない場合は古い項目を削除し、「＋」で下のアプリを追加してください。|이미 켜져 있다면 다시 확인하세요. 여전히 인식되지 않으면 기존 항목을 제거한 후 ＋로 아래 앱을 추가하세요.
系统仍未授权当前副本。可重启检测，或重置后重新授权。|macOS aún no ha autorizado esta copia. Reinicia la app para comprobarlo o restablece el permiso y vuelve a concederlo.|このコピーはまだ許可されていません。アプリを再起動して確認するか、権限をリセットして再度許可してください。|macOS에서 이 앱 사본을 아직 허용하지 않았습니다. 앱을 재시동해 확인하거나 권한을 재설정한 후 다시 허용하세요.
重置失败。请在辅助功能列表中用「−」移除 FoldSpace，再用「＋」添加下方应用。|No se pudo restablecer el acceso. En Accesibilidad, elimina FoldSpace con − y añade la app de abajo con +.|リセットできませんでした。アクセシビリティの一覧から「−」で FoldSpace を削除し、「＋」で下のアプリを追加してください。|재설정하지 못했습니다. 손쉬운 사용 목록에서 −로 FoldSpace를 제거한 후 ＋로 아래 앱을 추가하세요.
请从菜单栏退出 FoldSpace，再从下方位置打开。|Sal de FoldSpace desde la barra de menús y ábrela de nuevo desde la ubicación indicada abajo.|メニューバーから FoldSpace を終了し、下の場所から開き直してください。|메뉴 막대에서 FoldSpace를 종료한 다음 아래 위치에서 다시 여세요.
台前调度已开启，关闭后将自动恢复平铺。|El organizador visual está activo. Al desactivarlo se reanudará la organización automática.|ステージマネージャがオンです。オフにすると自動配置が再開します。|스테이지 매니저가 켜져 있습니다. 끄면 자동 배치가 재개됩니다.
FoldSpace 已可调整窗口。点击下方按钮开始，按 ⌃⌥T 可暂停。|FoldSpace ya puede organizar las ventanas. Pulsa el botón de abajo para empezar y ⌃⌥T para pausar.|FoldSpace でウインドウを配置できるようになりました。下のボタンで開始し、⌃⌥T で一時停止できます。|이제 FoldSpace에서 창을 배치할 수 있습니다. 아래 버튼을 눌러 시작하고 ⌃⌥T로 일시 정지하세요.
在「系统设置 → 隐私与安全性 → 辅助功能」中开启 FoldSpace。|Activa FoldSpace en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad.|「システム設定 → プライバシーとセキュリティ → アクセシビリティ」で FoldSpace をオンにしてください。|시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 FoldSpace를 켜세요.
当前运行的应用|Copia en ejecución|実行中のアプリ|실행 중인 앱
在访达中显示|Mostrar en Finder|Finder に表示|Finder에서 보기
重启检测|Reiniciar y comprobar|再起動して確認|재시동 후 확인
重置授权…|Restablecer acceso…|権限をリセット…|권한 재설정…
仅重置 FoldSpace 的辅助功能权限？|¿Restablecer el permiso de accesibilidad solo para FoldSpace?|FoldSpace のアクセシビリティ権限だけをリセットしますか？|FoldSpace의 손쉬운 사용 권한만 재설정할까요?
将移除这项授权记录。你需要重新允许 FoldSpace。其他应用和已保存的布局不受影响。|Se eliminará el registro del permiso. Tendrás que volver a autorizar FoldSpace. Las demás apps y las distribuciones guardadas no se verán afectadas.|この権限の記録を削除します。FoldSpace を再度許可する必要があります。ほかのアプリや保存済みのレイアウトには影響しません。|이 권한 기록이 삭제됩니다. FoldSpace를 다시 허용해야 합니다. 다른 앱과 저장된 레이아웃에는 영향을 주지 않습니다.
重置并重新申请|Restablecer y volver a solicitar|リセットして再要求|재설정 후 다시 요청
另一份 FoldSpace 正在运行|Ya se está ejecutando otra copia de FoldSpace|別の FoldSpace が実行中です|다른 FoldSpace 사본이 실행 중입니다
请先从菜单栏退出这份应用，再打开想授权的版本。|Sal de esta copia desde la barra de menús y abre la versión que quieras autorizar.|メニューバーからこのアプリを終了してから、許可したいバージョンを開いてください。|메뉴 막대에서 이 앱을 종료한 다음 권한을 허용할 버전을 여세요.

验证分屏|Probar mosaico|配置をテスト|창 배치 테스트
本版更新|Novedades|このバージョンの変更点|새로운 기능
返回应用会自动复查辅助功能权限。|Al volver a la app se comprueba el permiso de accesibilidad.|アプリに戻るとアクセシビリティの権限を自動で再確認します。|앱으로 돌아오면 손쉬운 사용 권한을 자동으로 다시 확인합니다.
可用两个临时窗口验证分屏。|Puedes probar el mosaico con dos ventanas temporales.|2 つの一時ウインドウで自動配置をテストできます。|임시 창 두 개로 화면 분할을 테스트할 수 있습니다.
需要辅助功能权限。仅移动两个临时测试窗口，保留现有窗口位置。|Se requiere acceso de accesibilidad. Solo se moverán las dos ventanas de prueba. Las tuyas seguirán en su sitio.|アクセシビリティの許可が必要です。テスト用の 2 つのウインドウだけを移動し、ほかのウインドウの位置は変えません。|손쉬운 사용 권한이 필요합니다. 임시 테스트 창 두 개만 이동하고 기존 창 위치는 유지합니다.
重播演示|Repetir demostración|デモを再生|데모 다시 보기
单独设置的屏幕|Pantallas personalizadas|個別に設定した画面|개별 설정한 화면
使用默认布局|Usar valores por omisión|デフォルトに戻す|기본 레이아웃 사용
窗口已堆叠|Ventanas apiladas|ウインドウを重ねました|창을 쌓았습니다

系统拒绝了窗口访问，请重新检查辅助功能权限。|macOS ha denegado el acceso a las ventanas. Revisa el permiso de accesibilidad.|macOS がウインドウへのアクセスを拒否しました。アクセシビリティの権限を再確認してください。|macOS에서 창 접근을 거부했습니다. 손쉬운 사용 권한을 다시 확인하세요.
无法读取当前桌面，请切回普通桌面重试。|No se puede leer este escritorio. Vuelve a un escritorio normal e inténtalo de nuevo.|現在のデスクトップを読み取れません。通常のデスクトップに戻って再試行してください。|현재 데스크탑을 읽을 수 없습니다. 일반 데스크탑으로 돌아가 다시 시도하세요.
应用没有响应窗口读取请求，请稍后重试。|Las apps no respondieron a tiempo. Vuelve a intentarlo en unos instantes.|アプリからウインドウ情報の応答がありません。しばらくしてから再試行してください。|앱이 창 정보 요청에 응답하지 않았습니다. 잠시 후 다시 시도하세요.
未找到普通窗口。请打开两个访达窗口，退出全屏模式。|No hay ventanas normales. Abre dos ventanas del Finder fuera del modo de pantalla completa.|通常のウインドウが見つかりません。フルスクリーンを解除し、Finder のウインドウを 2 つ開いてください。|일반 창을 찾지 못했습니다. 전체 화면을 종료하고 Finder 창 두 개를 여세요.
当前窗口不支持移动或调整尺寸。|Estas ventanas no admiten cambios de posición o tamaño.|現在のウインドウは移動またはサイズ変更に対応していません。|현재 창은 이동하거나 크기를 조절할 수 없습니다.
窗口已排除或设为悬浮。请检查「应用」设置。|Todas las ventanas están excluidas o flotando. Revisa los ajustes de Apps.|すべてのウインドウが除外またはフロート表示されています。「アプリ」の設定を確認してください。|모든 창이 제외되었거나 띄워져 있습니다. ‘앱’ 설정을 확인하세요.
 个窗口未按目标位置就位| ventanas no se colocaron como se esperaba| 件のウインドウを指定どおりに配置できませんでした|개 창을 지정한 위치에 배치하지 못했습니다
 个窗口因尺寸限制已悬浮| ventanas flotantes por límites de tamaño| 件のウインドウをサイズ制限によりフロート表示しました|개 창이 크기 제한으로 인해 띄워졌습니다
当前只有一个可平铺窗口。再开一个普通窗口即可分屏。|Solo hay una ventana disponible. Abre otra ventana normal para dividir la pantalla.|配置できるウインドウは 1 つだけです。通常のウインドウをもう 1 つ開くと画面が分割されます。|배치할 수 있는 창이 하나뿐입니다. 일반 창을 하나 더 열면 화면이 분할됩니다.
窗口正叠放在同一格，请提高上限或移出堆叠。|Las ventanas comparten una celda. Aumenta el límite o saca una ventana de la pila.|ウインドウが同じ枠に重なっています。上限を増やすか、スタックから移動してください。|창이 한 칸에 모여 있습니다. 창 개수 제한을 늘리거나 스택에서 창을 꺼내세요.
正在移动并核对两个测试窗口…|Moviendo y comprobando dos ventanas de prueba…|テスト用の 2 つのウインドウを移動して確認中…|테스트 창 두 개를 이동하고 확인하는 중…
授权后才能移动其他应用的窗口。|Permite el acceso de accesibilidad para mover ventanas de otras apps.|ほかのアプリのウインドウを移動するには、アクセシビリティを許可してください。|다른 앱의 창을 이동하려면 손쉬운 사용 권한을 허용하세요.
布局已保存。点击开启后，当前桌面的窗口会自动排列。|Distribución guardada. Activa el mosaico para organizar las ventanas de este escritorio.|レイアウトを保存しました。自動配置を開始すると、このデスクトップのウインドウが並びます。|레이아웃을 저장했습니다. 자동 배치를 시작하면 현재 데스크탑의 창이 정리됩니다.
请在控制中心关闭台前调度，平铺将自动恢复。|Desactiva el organizador visual en el centro de control para reanudar el mosaico.|コントロールセンターでステージマネージャをオフにすると、自動配置が再開します。|제어 센터에서 스테이지 매니저를 끄면 자동 배치가 재개됩니다.

分屏验证通过|Mosaico verificado|配置テストに成功しました|창 배치 테스트 통과
请允许 FoldSpace 使用辅助功能。|Permite a FoldSpace usar Accesibilidad.|FoldSpace にアクセシビリティの使用を許可してください。|FoldSpace에 손쉬운 사용 권한을 허용하세요.
测试工具未启动，请使用完整的 FoldSpace.app。|No se pudo iniciar la prueba. Usa el paquete completo de FoldSpace.app.|テストツールを起動できません。完全な FoldSpace.app を使用してください。|테스트 도구를 시작할 수 없습니다. 완전한 FoldSpace.app 패키지를 사용하세요.
当前桌面没有足够的分屏空间。|No hay espacio suficiente en este escritorio.|このデスクトップには画面を分割する余裕がありません。|이 데스크탑에 화면을 분할할 공간이 부족합니다.
未能识别两个测试窗口。请在普通桌面重试。|No se detectaron ambas ventanas de prueba. Inténtalo de nuevo en un escritorio normal.|テスト用のウインドウを 2 つとも確認できませんでした。通常のデスクトップで再試行してください。|테스트 창 두 개를 모두 찾지 못했습니다. 일반 데스크탑에서 다시 시도하세요.
已找到窗口，但实际位置与目标不符。|Se detectaron ambas ventanas, pero no alcanzaron las posiciones previstas.|ウインドウは見つかりましたが、実際の位置が指定と異なります。|창을 찾았지만 실제 위치가 목표 위치와 다릅니다.
可调整|Ajustables|サイズ変更可能|크기 조절 가능
写入失败|Escrituras fallidas|書き込み失敗|쓰기 실패
两个独立测试窗口已分开，系统读回的位置和大小均符合布局。|Las dos ventanas de prueba se han separado. Las posiciones y los tamaños que indica macOS coinciden con la distribución.|2 つのテストウインドウを分けて配置しました。macOS から取得した位置とサイズはレイアウトどおりです。|두 테스트 창을 분리해 배치했습니다. 시스템에서 확인한 위치와 크기가 모두 레이아웃과 일치합니다.
请确认授权的是当前副本，并暂停其他分屏软件后重试。|Comprueba que has autorizado esta copia, pausa los demás gestores de ventanas y vuelve a intentarlo.|このアプリに権限があることを確認し、ほかのウインドウ管理アプリを一時停止して再試行してください。|현재 앱 사본에 권한이 있는지 확인하고 다른 창 관리 앱을 일시 정지한 후 다시 시도하세요.

窗口需要更多空间|Esta ventana necesita más espacio|このウインドウには広い領域が必要です|이 창에 더 넓은 공간이 필요합니다
本屏平铺数量|Ventanas en esta pantalla|この画面のウインドウ数|이 화면의 창 개수
此应用不再提示|No avisar para esta app|このアプリでは今後表示しない|이 앱에 다시 표시 안 함
保持悬浮|Mantener flotante|フロートのままにする|계속 띄우기
已关闭空间提示的应用|Apps sin avisos de tamaño|サイズの通知をオフにしたアプリ|공간 부족 알림을 끈 앱
重新提示|Volver a avisar|再び表示|다시 표시
快捷操作|Acciones rápidas|クイック操作|빠른 동작
菜单栏|Barra de menús|メニューバー|메뉴 막대
打开新窗口时自动分屏，关闭时其余窗口补位。|Las ventanas se organizan al abrirse. Al cerrar una, las demás ocupan su espacio.|ウインドウを開くと自動で並び、閉じるとほかのウインドウが空いた場所を埋めます。|새 창을 열면 자동으로 배치되고 창을 닫으면 나머지 창이 빈자리를 채웁니다.
点击窗口上方的橙色标记切换堆叠。|Haz clic en una marca naranja sobre la ventana para cambiar de ventana en la pila.|ウインドウ上部のオレンジ色の印をクリックすると、スタック内で切り替えられます。|창 위의 주황색 표시를 클릭하면 스택 안에서 창을 전환할 수 있습니다.
按住切换快捷键，再点选窗口。|Mantén pulsado el atajo de cambio y haz clic en una ventana.|切り替えのショートカットを押したままウインドウをクリックします。|창 전환 단축키를 누른 채 창을 클릭하세요.
进阶工具|Herramientas avanzadas|応用機能|고급 도구
再开一个窗口|Añadir ventana|もう 1 つ開く|창 하나 더 열기
布局预览|Vista previa|レイアウトのプレビュー|레이아웃 미리 보기
没有可平铺的窗口|No hay ventanas disponibles|配置できるウインドウがありません|배치할 수 있는 창이 없습니다
功能演示|Ver demostración|機能デモ|기능 데모
正在验证分屏|Probando el mosaico|配置をテスト中|창 배치 테스트 중
左右分屏|Izquierda y derecha|左右に分割|좌우 분할
上下分屏|Arriba y abajo|上下に分割|상하 분할
排列当前屏幕最前面的两个可调整窗口|Organiza las dos ventanas ajustables que están al frente en esta pantalla|この画面の手前にある、サイズ変更可能な 2 つのウインドウを並べます|이 화면에서 크기를 조절할 수 있는 맨 앞 창 두 개를 나란히 배치합니다
检查辅助功能权限|Comprobar accesibilidad|アクセシビリティを確認|손쉬운 사용 권한 확인

点击开启后，当前桌面的窗口会自动排列。|Activa el mosaico para organizar las ventanas de este escritorio.|自動配置を開始すると、このデスクトップのウインドウが並びます。|자동 배치를 시작하면 현재 데스크탑의 창이 정리됩니다.
已识别|Detectadas|検出済み|인식됨
已就位|En su sitio|配置済み|배치됨
"""
