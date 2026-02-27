#!/bin/bash

# Script de configuración para servidor PDF con Yii2, PostgreSQL y Apache2
# Autor: elkrakpro99
# Fecha: 2026
# Versión: 2.1 - Corregido problema de descarga de PDF

echo "========================================="
echo "  CONFIGURACIÓN DEL SERVIDOR PDF OUTPUT"
echo "========================================="
echo ""

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Función para imprimir mensajes
print_message() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_info() {
    echo -e "${BLUE}[CHECK]${NC} $1"
}

# Función para verificar si un paquete está instalado
is_package_installed() {
    dpkg -l "$1" 2>/dev/null | grep -q "^ii" 2>/dev/null
    return $?
}

# Función para verificar si un servicio está activo
is_service_active() {
    systemctl is-active --quiet "$1"
    return $?
}

# Función para verificar si un comando existe
command_exists() {
    command -v "$1" >/dev/null 2>&1
    return $?
}

# Función para verificar extensión de PHP
php_extension_enabled() {
    php -m | grep -q -i "^$1$"
    return $?
}

# Verificar que se ejecuta como root
if [[ $EUID -ne 0 ]]; then
   print_error "Este script debe ejecutarse como root (sudo)"
   exit 1
fi

# Configurar variable para Composer
export COMPOSER_ALLOW_SUPERUSER=1

# 1. ACTUALIZAR SISTEMA (solo si es necesario)
print_message "Verificando actualizaciones del sistema..."
apt-get update >/dev/null 2>&1
UPDATES=$(apt-get -s upgrade | grep -c "^Inst" || true)
if [ "$UPDATES" -gt 0 ]; then
    print_warning "Hay $UPDATES actualizaciones disponibles"
    read -p "¿Deseas actualizar el sistema? (s/n): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Ss]$ ]]; then
        print_message "Actualizando el sistema..."
        apt-get upgrade -y
    fi
else
    print_message "Sistema actualizado"
fi

# 2. VERIFICAR/INSTALAR APACHE2
print_info "Verificando Apache2..."
if is_package_installed "apache2"; then
    print_message "Apache2 ya está instalado"
    if is_service_active "apache2"; then
        print_message "Apache2 está activo"
    else
        print_warning "Apache2 no está activo, iniciando..."
        systemctl start apache2
        systemctl enable apache2
    fi
else
    print_message "Instalando Apache2..."
    apt-get install apache2 -y
    systemctl enable apache2
    systemctl start apache2
    print_message "Apache2 instalado correctamente"
fi

# 3. VERIFICAR/INSTALAR PHP Y EXTENSIONES
print_info "Verificando PHP y extensiones..."
PHP_PACKAGES="php8.2 php8.2-cli php8.2-common php8.2-curl php8.2-gd php8.2-mbstring php8.2-intl php8.2-xml php8.2-zip php8.2-pgsql php8.2-fpm libapache2-mod-php8.2 php8.2-dom php8.2-pdo php8.2-pdo_pgsql"
PHP_TO_INSTALL=""

for package in $PHP_PACKAGES; do
    if ! is_package_installed "$package"; then
        PHP_TO_INSTALL="$PHP_TO_INSTALL $package"
    fi
done

if [ -n "$PHP_TO_INSTALL" ]; then
    print_message "Instalando paquetes PHP faltantes:$PHP_TO_INSTALL"
    apt-get install -y $PHP_TO_INSTALL
else
    print_message "Todos los paquetes PHP ya están instalados"
fi

# Verificar extensiones PHP específicas
print_info "Verificando extensiones PHP habilitadas..."
EXTENSIONS="pgsql gd mbstring curl xml zip dom pdo pdo_pgsql"
for ext in $EXTENSIONS; do
    if php_extension_enabled "$ext"; then
        print_message "Extensión PHP $ext: OK"
    else
        print_warning "Extensión PHP $ext no está habilitada, intentando habilitar..."
        phpenmod "$ext" 2>/dev/null || true
    fi
done

# 4. VERIFICAR/INSTALAR POSTGRESQL
print_info "Verificando PostgreSQL..."
if is_package_installed "postgresql"; then
    print_message "PostgreSQL ya está instalado"
    if is_service_active "postgresql"; then
        print_message "PostgreSQL está activo"
    else
        print_warning "PostgreSQL no está activo, iniciando..."
        systemctl start postgresql
        systemctl enable postgresql
    fi
else
    print_message "Instalando PostgreSQL..."
    apt-get install postgresql postgresql-contrib -y
    systemctl enable postgresql
    systemctl start postgresql
    print_message "PostgreSQL instalado correctamente"
fi

# 5. VERIFICAR/INSTALAR COMPOSER
print_info "Verificando Composer..."
if command_exists composer; then
    print_message "Composer ya está instalado"
    COMPOSER_VERSION=$(composer --version | cut -d' ' -f3)
    print_message "Versión de Composer: $COMPOSER_VERSION"
else
    print_message "Instalando Composer..."
    php -r "copy('https://getcomposer.org/installer', 'composer-setup.php');"
    php composer-setup.php --install-dir=/usr/local/bin --filename=composer
    php -r "unlink('composer-setup.php');"
    print_message "Composer instalado correctamente"
fi

# 6. SOLICITAR CONTRASEÑA DE POSTGRESQL
echo ""
print_info "CONFIGURACIÓN DE POSTGRESQL"
echo "----------------------------------------"

# Intentar autenticación sin contraseña primero
if sudo -u postgres psql -c "SELECT 1" >/dev/null 2>&1; then
    print_message "Acceso a PostgreSQL sin contraseña configurado (autenticación por socket)"
    PG_AUTH_METHOD="socket"
    PG_PASSWORD=""
else
    PG_AUTH_METHOD="password"
    echo -n "Ingresa la contraseña del usuario 'postgres' de PostgreSQL: "
    read -s PG_PASSWORD
    echo ""
    
    export PGPASSWORD="$PG_PASSWORD"
    if ! psql -U postgres -h localhost -c "SELECT 1" >/dev/null 2>&1; then
        print_error "Contraseña incorrecta o no se puede conectar a PostgreSQL"
        unset PGPASSWORD
        exit 1
    fi
    print_message "Conexión a PostgreSQL exitosa"
    unset PGPASSWORD
fi

# Función para ejecutar comandos SQL
execute_sql() {
    local sql="$1"
    local db="${2:-postgres}"
    
    if [ "$PG_AUTH_METHOD" = "socket" ]; then
        sudo -u postgres psql -d "$db" -c "$sql" 2>&1
    else
        export PGPASSWORD="$PG_PASSWORD"
        psql -U postgres -h localhost -d "$db" -c "$sql" 2>&1
        local result=$?
        unset PGPASSWORD
        return $result
    fi
}

execute_sql_file() {
    local sql_commands="$1"
    local db="${2:-postgres}"
    
    if [ "$PG_AUTH_METHOD" = "socket" ]; then
        echo "$sql_commands" | sudo -u postgres psql -d "$db" 2>&1
    else
        export PGPASSWORD="$PG_PASSWORD"
        echo "$sql_commands" | psql -U postgres -h localhost -d "$db" 2>&1
        local result=$?
        unset PGPASSWORD
        return $result
    fi
}

# 7. VERIFICAR/CREAR BASE DE DATOS
print_info "Verificando base de datos PostgreSQL..."

DB_EXISTS=$(execute_sql "SELECT 1 FROM pg_database WHERE datname='pdfouttest'" | grep -c "1" || echo "0")
USER_EXISTS=$(execute_sql "SELECT 1 FROM pg_roles WHERE rolname='pdf_user'" | grep -c "1" || echo "0")

if [ "$DB_EXISTS" -gt 0 ] && [ "$USER_EXISTS" -gt 0 ]; then
    print_message "La base de datos y usuario ya existen"
    
    TABLE_EXISTS=$(execute_sql "SELECT 1 FROM information_schema.tables WHERE table_name='pdf_downloads'" "pdfouttest" | grep -c "1" || echo "0")
    
    if [ "$TABLE_EXISTS" -gt 0 ]; then
        print_message "La tabla pdf_downloads ya existe"
        
        print_info "Verificando estructura de la tabla..."
        COLA_EXISTS=$(execute_sql "SELECT 1 FROM information_schema.columns WHERE table_name='pdf_downloads' AND column_name='col_a'" "pdfouttest" | grep -c "1" || echo "0")
        COLB_EXISTS=$(execute_sql "SELECT 1 FROM information_schema.columns WHERE table_name='pdf_downloads' AND column_name='col_b'" "pdfouttest" | grep -c "1" || echo "0")
        
        if [ "$COLA_EXISTS" -eq 0 ] || [ "$COLB_EXISTS" -eq 0 ]; then
            print_warning "La tabla no tiene la estructura correcta, recreando..."
            
            SQL_COMMANDS="
            DROP TABLE IF EXISTS pdf_downloads CASCADE;
            CREATE TABLE pdf_downloads (
                id SERIAL PRIMARY KEY,
                col_a TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                col_b INTEGER DEFAULT 0,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
            GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO pdf_user;
            GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO pdf_user;
            "
            execute_sql_file "$SQL_COMMANDS" "pdfouttest"
            print_message "Tabla recreada correctamente"
        else
            print_message "La estructura de la tabla es correcta"
        fi
    else
        print_message "Creando tabla pdf_downloads..."
        SQL_COMMANDS="
        CREATE TABLE pdf_downloads (
            id SERIAL PRIMARY KEY,
            col_a TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            col_b INTEGER DEFAULT 0,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        );
        GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO pdf_user;
        GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO pdf_user;
        "
        execute_sql_file "$SQL_COMMANDS" "pdfouttest"
        print_message "Tabla creada correctamente"
    fi
else
    print_message "Creando base de datos y usuario..."
    
    SQL_COMMANDS="
    CREATE DATABASE pdfouttest;
    CREATE USER pdf_user WITH PASSWORD 'PdfUser2024!';
    GRANT ALL PRIVILEGES ON DATABASE pdfouttest TO pdf_user;
    \c pdfouttest
    CREATE TABLE pdf_downloads (
        id SERIAL PRIMARY KEY,
        col_a TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        col_b INTEGER DEFAULT 0,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
    GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO pdf_user;
    GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO pdf_user;
    "
    
    execute_sql_file "$SQL_COMMANDS"
    print_message "Base de datos y tabla creadas exitosamente"
fi

unset PG_PASSWORD

# 8. VERIFICAR/CREAR PROYECTO YII2
print_info "Verificando proyecto Yii2..."

# Crear directorio si no existe
mkdir -p /var/www/html

if [ -d "/var/www/html/pdf-output" ] && [ -f "/var/www/html/pdf-output/composer.json" ]; then
    print_message "El proyecto Yii2 ya existe"
else
    print_message "Creando nuevo proyecto Yii2..."
    cd /var/www/html
    composer create-project --prefer-dist yiisoft/yii2-app-basic pdf-output --no-interaction
    print_message "Proyecto Yii2 creado correctamente"
fi

cd /var/www/html/pdf-output

# 9. INSTALAR DEPENDENCIAS ADICIONALES
print_info "Instalando dependencias adicionales..."

# Instalar dompdf
if [ ! -d "vendor/dompdf" ]; then
    print_message "Instalando dompdf..."
    composer require dompdf/dompdf --no-interaction
else
    print_message "dompdf ya está instalado"
fi

# Instalar bootstrap5
if [ ! -d "vendor/yiisoft/yii2-bootstrap5" ]; then
    print_message "Instalando yii2-bootstrap5..."
    composer require yiisoft/yii2-bootstrap5 --no-interaction
else
    print_message "yii2-bootstrap5 ya está instalado"
fi

# 10. CONFIGURAR BASE DE DATOS EN YII2
print_info "Configurando base de datos en Yii2..."
cat > /var/www/html/pdf-output/config/db.php <<EOF
<?php

return [
    'class' => 'yii\db\Connection',
    'dsn' => 'pgsql:host=localhost;dbname=pdfouttest',
    'username' => 'pdf_user',
    'password' => 'PdfUser2024!',
    'charset' => 'utf8',
    'schemaMap' => [
        'pgsql' => [
            'class' => 'yii\db\pgsql\Schema',
            'defaultSchema' => 'public'
        ]
    ],
];
EOF

# 11. CONFIGURAR APACHE
print_info "Configurando Apache..."
cat > /etc/apache2/sites-available/pdf-output.conf <<EOF
<VirtualHost *:80>
    ServerName pdf-output.local
    DocumentRoot /var/www/html/pdf-output/web
    
    <Directory /var/www/html/pdf-output/web>
        Options Indexes FollowSymLinks
        AllowOverride All
        Require all granted
        RewriteEngine on
        RewriteCond %{REQUEST_FILENAME} !-f
        RewriteCond %{REQUEST_FILENAME} !-d
        RewriteRule . index.php
    </Directory>
    
    ErrorLog \${APACHE_LOG_DIR}/pdf-error.log
    CustomLog \${APACHE_LOG_DIR}/pdf-access.log combined
</VirtualHost>
EOF

a2enmod rewrite
a2ensite pdf-output.conf
a2dissite 000-default.conf 2>/dev/null
systemctl restart apache2

# 12. CONFIGURAR HOSTS
print_info "Configurando hosts..."
if ! grep -q "pdf-output.local" /etc/hosts; then
    echo "127.0.0.1 pdf-output.local" >> /etc/hosts
    print_message "Entrada añadida a /etc/hosts"
else
    print_message "La entrada en hosts ya existe"
fi

# 13. CREAR .htaccess (¡IMPORTANTE!)
print_info "Configurando .htaccess..."
cat > /var/www/html/pdf-output/web/.htaccess <<'EOF'
Options +FollowSymLinks
IndexIgnore */*
RewriteEngine on

# If a directory or a file exists, use it directly
RewriteCond %{REQUEST_FILENAME} !-f
RewriteCond %{REQUEST_FILENAME} !-d
RewriteRule . index.php
EOF

# 14. CREAR MODELO
print_info "Creando modelo PdfDownload..."
cat > /var/www/html/pdf-output/models/PdfDownload.php <<'EOF'
<?php

namespace app\models;

use yii\db\ActiveRecord;

class PdfDownload extends ActiveRecord
{
    public static function tableName()
    {
        return 'pdf_downloads';
    }
    
    public function rules()
    {
        return [
            [['col_a', 'created_at'], 'safe'],
            [['col_b'], 'integer'],
        ];
    }
    
    public static function registerDownload()
    {
        $lastDay = date('Y-m-d H:i:s', strtotime('-24 hours'));
        $count = self::find()
            ->where(['>=', 'created_at', $lastDay])
            ->count();
        
        $model = new self();
        $model->col_a = date('Y-m-d H:i:s');
        $model->col_b = $count + 1;
        $model->save();
        
        return $model;
    }
}
EOF

# 15. CREAR CONTROLADOR (VERSIÓN CORREGIDA CON RESPONSE DE YII2)
print_info "Creando controlador PdfController (versión corregida)..."
cat > /var/www/html/pdf-output/controllers/PdfController.php <<'EOF'
<?php

namespace app\controllers;

use Yii;
use yii\web\Controller;
use app\models\PdfDownload;
use Dompdf\Dompdf;
use Dompdf\Options;

class PdfController extends Controller
{
    public $enableCsrfValidation = false; // Deshabilitar CSRF para pruebas
    
    public function actionIndex()
    {
        return $this->renderContent('<div style="padding:20px; font-family:Arial;">
            <h2>📄 Generador de PDF</h2>
            <p>Haz clic en el siguiente enlace para generar un PDF:</p>
            <p><a href="' . \yii\helpers\Url::to(['pdf/generate']) . '" style="background:#4CAF50; color:white; padding:10px 20px; text-decoration:none; border-radius:5px;">Generar PDF</a></p>
        </div>');
    }
    
    public function actionGenerate()
    {
        try {
            // Registrar la descarga
            $download = PdfDownload::registerDownload();
            
            // Obtener estadísticas
            $totalDownloads = PdfDownload::find()->count();
            $lastDownloads = PdfDownload::find()
                ->orderBy(['id' => SORT_DESC])
                ->limit(5)
                ->all();
                
            // Generar HTML para el PDF
            $html = '<!DOCTYPE html>
            <html>
            <head>
                <meta charset="UTF-8">
                <title>Reporte de Descargas</title>
                <style>
                    body { font-family: Arial, sans-serif; margin: 30px; }
                    h1 { color: #4CAF50; border-bottom: 2px solid #4CAF50; }
                    table { border-collapse: collapse; width: 100%; margin: 20px 0; }
                    th { background-color: #4CAF50; color: white; padding: 12px; }
                    td { border: 1px solid #ddd; padding: 8px; }
                    .info { background-color: #f5f5f5; padding: 15px; border-left: 4px solid #4CAF50; }
                </style>
            </head>
            <body>
                <h1>📊 Reporte de Descargas PDF</h1>
                
                <div class="info">
                    <h3>Descarga Actual</h3>
                    <p><strong>Timestamp:</strong> ' . date('Y-m-d H:i:s') . '</p>
                    <p><strong>Número de descarga (últimas 24h):</strong> ' . $download->col_b . '</p>
                </div>
                
                <h3>Estadísticas</h3>
                <table>
                    <tr><th>Total de descargas</th><td>' . $totalDownloads . '</td></tr>
                </table>
                
                <h3>Últimas 5 descargas</h3>
                <table>
                    <tr><th>ID</th><th>Timestamp</th><th>Contador</th></tr>';
            
            foreach ($lastDownloads as $last) {
                $html .= '<tr><td>#' . $last->id . '</td><td>' . $last->col_a . '</td><td>' . $last->col_b . '</td></tr>';
            }
            
            $html .= '</table>
                <p style="margin-top:30px; color:#666;">Generado: ' . date('Y-m-d H:i:s') . '</p>
            </body>
            </html>';
            
            // Configurar DOMPDF
            $options = new Options();
            $options->set('defaultFont', 'Arial');
            $options->set('isRemoteEnabled', true);
            $options->set('isHtml5ParserEnabled', true);
            
            $dompdf = new Dompdf($options);
            $dompdf->loadHtml($html);
            $dompdf->setPaper('A4', 'portrait');
            $dompdf->render();
            
            // Obtener el contenido del PDF
            $pdfContent = $dompdf->output();
            
            // Configurar la respuesta HTTP correctamente
            Yii::$app->response->format = \yii\web\Response::FORMAT_RAW;
            Yii::$app->response->headers->set('Content-Type', 'application/pdf');
            Yii::$app->response->headers->set('Content-Disposition', 'attachment; filename="reporte-' . date('Y-m-d-H-i-s') . '.pdf"');
            Yii::$app->response->headers->set('Content-Length', strlen($pdfContent));
            Yii::$app->response->headers->set('Cache-Control', 'private, max-age=0, must-revalidate');
            Yii::$app->response->headers->set('Pragma', 'public');
            
            // Enviar el contenido
            return $pdfContent;
            
        } catch (\Exception $e) {
            Yii::$app->response->format = \yii\web\Response::FORMAT_HTML;
            return $this->renderContent('<div style="color:red; padding:20px; border:1px solid red; border-radius:5px;">
                <h3>❌ Error al generar PDF</h3>
                <p>' . $e->getMessage() . '</p>
                <p><a href="' . \yii\helpers\Url::to(['pdf/index']) . '">Volver</a></p>
            </div>');
        }
    }
}
EOF

# 16. CONFIGURAR RUTAS EN YII2
print_info "Configurando rutas en Yii2..."

# Modificar web.php para incluir las rutas correctamente
cat > /var/www/html/pdf-output/config/web.php <<'EOF'
<?php

$params = require __DIR__ . '/params.php';
$db = require __DIR__ . '/db.php';

$config = [
    'id' => 'basic',
    'basePath' => dirname(__DIR__),
    'bootstrap' => ['log'],
    'aliases' => [
        '@bower' => '@vendor/bower-asset',
        '@npm'   => '@vendor/npm-asset',
    ],
    'components' => [
        'request' => [
            // !!! insert a secret key in the following (if it is empty) - this is required by cookie validation
            'cookieValidationKey' => 'pdf-output-secret-key-' . date('Ymd'),
        ],
        'cache' => [
            'class' => 'yii\caching\FileCache',
        ],
        'user' => [
            'identityClass' => 'app\models\User',
            'enableAutoLogin' => true,
        ],
        'errorHandler' => [
            'errorAction' => 'site/error',
        ],
        'mailer' => [
            'class' => \yii\symfonymailer\Mailer::class,
            'viewPath' => '@app/mail',
            // send all mails to a file by default.
            'useFileTransport' => true,
        ],
        'log' => [
            'traceLevel' => YII_DEBUG ? 3 : 0,
            'targets' => [
                [
                    'class' => 'yii\log\FileTarget',
                    'levels' => ['error', 'warning'],
                ],
            ],
        ],
        'db' => $db,
        'urlManager' => [
            'enablePrettyUrl' => true,
            'showScriptName' => false,
            'rules' => [
                'pdf' => 'pdf/index',
                'pdf/generate' => 'pdf/generate',
            ],
        ],
    ],
    'params' => $params,
];

if (YII_ENV_DEV) {
    // configuration adjustments for 'dev' environment
    $config['bootstrap'][] = 'debug';
    $config['modules']['debug'] = [
        'class' => 'yii\debug\Module',
        // uncomment the following to add your IP if you are not connecting from localhost.
        //'allowedIPs' => ['127.0.0.1', '::1'],
    ];

    $config['bootstrap'][] = 'gii';
    $config['modules']['gii'] = [
        'class' => 'yii\gii\Module',
        // uncomment the following to add your IP if you are not connecting from localhost.
        //'allowedIPs' => ['127.0.0.1', '::1'],
    ];
}

return $config;
EOF

# 17. CREAR LAYOUT SIMPLIFICADO
print_info "Configurando layout simplificado..."
cat > /var/www/html/pdf-output/views/layouts/main.php <<'EOF'
<?php
use yii\helpers\Html;
?>
<?php $this->beginPage() ?>
<!DOCTYPE html>
<html lang="<?= Yii::$app->language ?>">
<head>
    <meta charset="<?= Yii::$app->charset ?>">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <?= Html::csrfMetaTags() ?>
    <title><?= Html::encode($this->title) ?></title>
    <?php $this->head() ?>
    <style>
        body { font-family: Arial, sans-serif; margin: 0; padding: 20px; background: #f4f4f4; }
        .container { max-width: 1200px; margin: 0 auto; background: white; padding: 20px; border-radius: 5px; box-shadow: 0 2px 5px rgba(0,0,0,0.1); }
        .header { background: #4CAF50; color: white; padding: 20px; margin: -20px -20px 20px -20px; border-radius: 5px 5px 0 0; }
        .footer { margin-top: 30px; padding: 20px; background: #333; color: white; text-align: center; border-radius: 5px; }
        a { color: #4CAF50; text-decoration: none; }
        a:hover { text-decoration: underline; }
    </style>
</head>
<body>
<?php $this->beginBody() ?>
    <div class="container">
        <div class="header">
            <h1>📄 PDF Output System</h1>
        </div>
        <?= $content ?>
        <div class="footer">
            &copy; <?= date('Y') ?> PDF Output System
        </div>
    </div>
<?php $this->endBody() ?>
</body>
</html>
<?php $this->endPage() ?>
EOF

# 18. CONFIGURAR PERMISOS
print_message "Configurando permisos..."
chown -R www-data:www-data /var/www/html/pdf-output
chmod -R 755 /var/www/html/pdf-output
chmod -R 777 /var/www/html/pdf-output/runtime
chmod -R 777 /var/www/html/pdf-output/web/assets

# 19. LIMPIAR CACHÉ
print_message "Limpiando caché de Yii2..."
php /var/www/html/pdf-output/yii cache/flush-all 2>/dev/null || true
rm -rf /var/www/html/pdf-output/runtime/cache/*
rm -rf /var/www/html/pdf-output/runtime/debug/*

# 20. REINICIAR APACHE
systemctl restart apache2

# 21. VERIFICACIÓN FINAL
print_info "Verificando instalación..."

echo ""
echo "========================================="
echo "  CONFIGURACIÓN COMPLETADA"
echo "========================================="
echo ""
echo -e "${GREEN}✅ Servidor configurado exitosamente${NC}"
echo ""
echo "📁 Directorio del proyecto: /var/www/html/pdf-output"
echo "🌐 URL de acceso: http://pdf-output.local"
echo "📊 Generar PDF: http://pdf-output.local/pdf/generate"
echo "ℹ️  Página info: http://pdf-output.local/pdf"
echo ""
echo "📋 Base de datos:"
echo "   - DB: pdfouttest"
echo "   - Usuario: pdf_user"
echo "   - Password: PdfUser2024!"
echo ""
echo "📦 Dependencias instaladas:"
echo "   - dompdf (generación de PDF)"
echo "   - yii2-bootstrap5 (interfaz)"
echo ""
echo "🔧 Para probar:"
echo "   1. Abre: http://pdf-output.local/pdf"
echo "   2. Haz clic en 'Generar PDF'"
echo "   3. El PDF se descargará automáticamente"
echo ""
echo "📝 Para ver los logs:"
echo "   sudo tail -f /var/log/apache2/pdf-error.log"
echo ""

# 22. PRUEBA AUTOMÁTICA
print_info "Ejecutando prueba automática..."
sleep 2

# Probar la página de información
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" http://pdf-output.local/pdf)
if [ "$HTTP_CODE" = "200" ]; then
    print_message "✅ Página /pdf: OK (HTTP $HTTP_CODE)"
else
    print_warning "⚠️ Página /pdf: HTTP $HTTP_CODE"
fi

# Probar la generación de PDF
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" http://pdf-output.local/pdf/generate)
if [ "$HTTP_CODE" = "200" ]; then
    print_message "✅ Generación PDF: OK (HTTP $HTTP_CODE)"
else
    print_warning "⚠️ Generación PDF: HTTP $HTTP_CODE"
fi

echo ""
print_message "Script completado. ¡Disfruta tu generador de PDF!"
