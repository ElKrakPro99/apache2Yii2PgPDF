# 📄 PDF Server - Yii2 + PostgreSQL + DOMPDF

Script automatizado para despliege de servidor plantilla para generación de PDF con tracking de descargas.

---

## 🚀 **el script facilita:**

✅ Servidor Apache2 + PHP 8.2 + PostgreSQL  
✅ Proyecto Yii2 con generación de PDF usando DOMPDF  
✅ Base de datos con tracking automático  
✅ Configuración de virtual host y permisos  

---

## 📊 **Funcionamiento**

Cada vez que accedes a:  
**`http://pdf-output.local/pdf/generate`**

1. Se inserta un registro en PostgreSQL con:
   - **col_a**: timestamp actual
   - **col_b**: contador de descargas últimas 24h
2. Se genera y descarga un PDF con las estadísticas

---

## ⚡ **Instalación**

```bash
curl -O https://raw.githubusercontent.com/ElKrakPro99/apache2Yii2PgPDF/main/dbYii2PgPDF.sh
chmod +x dbYii2PgPDF.sh
sudo ./dbYii2PgPDF.sh
