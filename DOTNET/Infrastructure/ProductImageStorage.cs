using System;
using System.IO;
using System.Linq;
using Microsoft.Win32;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;

namespace ImagenPDF.Infrastructure
{
    /// <summary>Resuelve una sola carpeta física para guardar y publicar las fotos de productos.</summary>
    internal static class ProductImageStorage
    {
        private const string Key = @"HKEY_CURRENT_USER\Software\LibreriaDigital";
        private static string? activeRoot;

        private static string DefaultRoot()
        {
            var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (string.IsNullOrWhiteSpace(local)) throw new InvalidOperationException("No se pudo localizar la carpeta de datos del usuario.");
            return Path.Combine(local, "LibreriaDigital", "imagenes_dotnet");
        }

        public static string Root(IConfiguration configuration, IWebHostEnvironment environment)
        {
            // La ruta de lectura y escritura se mantiene fija hasta reiniciar el servidor.
            if (activeRoot != null) return activeRoot;
            var path = OperatingSystem.IsWindows() ? Registry.GetValue(Key, "Imagenes", null) as string : null;
            if (string.IsNullOrWhiteSpace(path)) path = configuration["ProductImages:Path"];
            if (string.IsNullOrWhiteSpace(path)) path = DefaultRoot();
            var root = Path.GetFullPath(path);
            var project = new DirectoryInfo(environment.ContentRootPath);
            if (project.Name.Equals("publicado", StringComparison.OrdinalIgnoreCase) && project.Parent != null)
                project = project.Parent;
            var relative = Path.GetRelativePath(project.FullName, root);
            if (!Path.IsPathRooted(relative) && relative != ".." && !relative.StartsWith(".." + Path.DirectorySeparatorChar))
                throw new InvalidOperationException("Elige una carpeta externa a DOTNET con ConfigurarImagenes.bat.");
            return activeRoot = root;
        }

        public static string ProductsFolder(IConfiguration configuration, IWebHostEnvironment environment) =>
            Path.Combine(Root(configuration, environment), "productos");

        /// <summary>Copies photos from previous ZIP deployments into persistent storage without overwriting files.</summary>
        public static int MigrateLegacyProductImages(IWebHostEnvironment environment, string persistentRoot)
        {
            var contentRoot = Path.GetFullPath(environment.ContentRootPath);
            var contentDirectory = new DirectoryInfo(contentRoot);
            var legacyRoots = contentDirectory.Name.Equals("publicado", StringComparison.OrdinalIgnoreCase) && contentDirectory.Parent != null
                ? new[] { Path.Combine(contentDirectory.Parent.FullName, "imagenes"), Path.Combine(contentRoot, "imagenes") }
                : new[] { Path.Combine(contentRoot, "imagenes"), Path.Combine(contentRoot, "publicado", "imagenes") };
            if (OperatingSystem.IsWindows())
            {
                var previous = Registry.GetValue(Key, "ImagenesAnteriores", null) as string;
                if (!string.IsNullOrWhiteSpace(previous) && Path.IsPathFullyQualified(previous))
                    legacyRoots = legacyRoots.Prepend(previous).ToArray();
                legacyRoots = legacyRoots.Append(DefaultRoot()).ToArray();
            }
            var targetFolder = Path.Combine(persistentRoot, "productos");
            Directory.CreateDirectory(targetFolder);
            var copied = 0;
            var comparison = OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;

            foreach (var legacyRoot in legacyRoots.Distinct(StringComparer.OrdinalIgnoreCase))
            {
                var sourceFolder = Path.Combine(legacyRoot, "productos");
                if (!Directory.Exists(sourceFolder) || string.Equals(Path.GetFullPath(sourceFolder), Path.GetFullPath(targetFolder), comparison))
                    continue;

                foreach (var sourcePath in Directory.EnumerateFiles(sourceFolder))
                {
                    var extension = Path.GetExtension(sourcePath);
                    if (!extension.Equals(".jpg", StringComparison.OrdinalIgnoreCase) && !extension.Equals(".jpeg", StringComparison.OrdinalIgnoreCase) && !extension.Equals(".png", StringComparison.OrdinalIgnoreCase))
                        continue;
                    var targetPath = Path.Combine(targetFolder, Path.GetFileName(sourcePath));
                    if (File.Exists(targetPath)) continue;
                    File.Copy(sourcePath, targetPath, overwrite: false);
                    copied++;
                }
            }

            if (OperatingSystem.IsWindows() && Registry.GetValue(Key, "Imagenes", null) is string selected &&
                string.Equals(selected, persistentRoot, StringComparison.OrdinalIgnoreCase))
                Registry.SetValue(Key, "ImagenesAnteriores", persistentRoot);
            return copied;
        }
    }
}
