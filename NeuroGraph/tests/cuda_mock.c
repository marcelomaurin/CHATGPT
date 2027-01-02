/* Test double only: synchronous CPU operations implementing the small CUDA ABI
 * used by NeuroGraphGPU. Never install these libraries outside test artifacts. */
#include <stdlib.h>
#include <string.h>
#include <stddef.h>

int cudaMalloc(void **p, size_t size) { *p = malloc(size); return *p ? 0 : 1; }
int cudaFree(void *p) { free(p); return 0; }
int cudaStreamCreateWithFlags(void **p, unsigned flags) {
    (void)flags; return cudaMalloc(p, 1);
}
int cudaStreamDestroy(void *p) { return cudaFree(p); }
int cudaStreamSynchronize(void *p) { (void)p; return 0; }
int cudaEventCreateWithFlags(void **p, unsigned flags) {
    return cudaStreamCreateWithFlags(p, flags);
}
int cudaEventDestroy(void *p) { return cudaFree(p); }
int cudaEventRecord(void *e, void *s) { return (!e || !s); }
int cudaStreamWaitEvent(void *s, void *e, unsigned flags) {
    (void)flags; return (!e || !s);
}
int cudaMemcpyAsync(void *d, const void *s, size_t n, int kind, void *stream) {
    if ((kind != 1 && kind != 2) || !d || !s || !stream) return 1;
    memcpy(d,s,n); return 0;
}

int cublasCreate_v2(void **p) { return cudaMalloc(p, 1); }
int cublasDestroy_v2(void *p) { return cudaFree(p); }
int cublasSetStream_v2(void *h, void *s) { return (!h || !s); }
int cublasSgemm_v2(void *h, int ta, int tb, int m, int n, int k,
    const float *alpha, const float *a, int lda, const float *b, int ldb,
    const float *beta, float *c, int ldc) {
    if (!h || !a || !b || !c || m <= 0 || n <= 0 || k <= 0 ||
        lda < (ta ? k : m) || ldb < (tb ? n : k) || ldc < m) return 1;
    for (int j=0; j<n; j++) for (int i=0; i<m; i++) {
        float sum = 0;
        for (int l=0; l<k; l++)
            sum += (ta ? a[l+i*lda] : a[i+l*lda]) *
                   (tb ? b[j+l*ldb] : b[l+j*ldb]);
        c[i+j*ldc] = (*alpha)*sum + (*beta == 0 ? 0 : (*beta)*c[i+j*ldc]);
    }
    return 0;
}
