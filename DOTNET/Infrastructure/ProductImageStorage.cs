using System;
using System.IO;
using System.Linq;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;

namespace ImagenPDF.Infrastructure
{
    /// <summary>Resuelve una sola carpeta física para guardar y publicar las fotos de productos.</summary>
    internal static class ProductImageStorage
    {
        public static string Root(IConfiguration configuration, IWebHostEnvironment environment)
        {
            var configuredPath = configuration["ProductImages:Path"];
            if (!string.IsNullOrWhiteSpace(configuredPath))
                return Path.GetFullPath(configuredPath);

            var localData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (string.IsNullOrWhiteSpace(localData))
                throw new InvalidOperationException("Windows no informó una carpeta local para guardar las imágenes de productos.");
            return Path.Combine(localData, "LibreriaDigital", "imagenes_dotnet");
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
                : new[] { Path.Combine(contentRoot, "imagenes") };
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
                    if (!extension.Equals(".jpg", StringComparison.OrdinalIgnoreCase) && !extension.Equals(".png", StringComparison.OrdinalIgnoreCase))
                        continue;
                    var targetPath = Path.Combine(targetFolder, Path.GetFileName(sourcePath));
                    if (File.Exists(targetPath)) continue;
                    File.Copy(sourcePath, targetPath, overwrite: false);
                    copied++;
                }
            }

            return copied;
        }
    }
}
